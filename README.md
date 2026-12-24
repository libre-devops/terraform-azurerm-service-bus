<!--
  Keep the title and badges OUTSIDE the centered <div>: the Terraform Registry's markdown renderer
  does not parse markdown inside an HTML block, so a # heading or [![badge]] in the div renders as
  literal text on the registry. Only the logo (HTML) goes in the div.
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="300">
    </picture>
  </a>
</div>

# Terraform Azure Service Bus

Azure Service Bus namespaces keyed by name, with queues, topics, subscriptions, filter rules,
and authorization rules nested per namespace, Entra ID first.

[![CI](https://github.com/libre-devops/terraform-azurerm-service-bus/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/terraform-azurerm-service-bus/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/libre-devops/terraform-azurerm-service-bus?sort=semver&label=release)](https://github.com/libre-devops/terraform-azurerm-service-bus/releases/latest)
[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
[![License](https://img.shields.io/github/license/libre-devops/terraform-azurerm-service-bus)](./LICENSE)

---

## Overview

Service Bus namespaces with their queues, topics, subscriptions, subscription filter rules,
authorization rules at all three scopes, CMK and geo-DR pairing, in one map, with the SKU and
filter rules checked at plan time:

- **Entra ID first**: `local_auth_enabled` defaults to false, so SAS is off and clients use the
  Service Bus data-plane roles. Authorization rules are SAS credentials, so defining any without
  flipping local auth on for that namespace fails the plan, not the apply; a `check` keeps
  SAS-enabled namespaces visible.
- **Sku rules at plan time**: Basic is queues only (no topics); `capacity` (messaging units 1,
  2, 4, 8, 16) and `premium_messaging_partitions` (1, 2, 4) are Premium only; entity-level
  partitioning and express are Basic/Standard only; network rule sets are Premium only; `manage`
  rules must also `listen` and `send`.
- **Filter rules typed both ways**: `SqlFilter` rules validate that `sql_filter` is set,
  `CorrelationFilter` rules validate their filter object, and optional SQL `action` stamps
  properties on matching messages. A `check` surfaces unfiltered subscriptions (fine for
  fan-out, worth confirming).
- **Nested maps, composite keys**: queues and topics under their namespace, subscriptions under
  their topic, rules under their subscription, flattened onto
  `namespace/topic/subscription/rule` keys for addressing and outputs.
- **System-assigned identity by default**: every namespace gets one unless `identity` is set;
  `identity = { type = "None" }` for none, or user-assigned identities with `identity_ids`. The
  `namespace_identities` output gives its principal id for role assignments. A
  `customer_managed_key` reads the key with a user-assigned identity, so it needs a `UserAssigned`
  type listing that identity.
- Sensible messaging defaults: dead-lettering on message expiry ON for queues and
  subscriptions, ten delivery attempts, batched operations on, TLS 1.2 minimum.

The resource group is passed by id and parsed. All attributes are exported, including the
sensitive rule connection strings and `*_ids_zipmap` maps for composition.

## Usage

```hcl
module "service_bus" {
  source  = "libre-devops/service-bus/azurerm"
  version = "~> 5.0"

  resource_group_id = module.rg.ids["rg-ldo-uks-prd-001"]
  location          = "uksouth"
  tags              = module.tags.tags

  namespaces = {
    "sb-ldo-uks-prd-001" = {
      queues = {
        "sbq-incident-intake" = {
          requires_session   = true
          max_delivery_count = 5
        }
      }

      topics = {
        "sbt-platform-events" = {
          subscriptions = {
            "sbtsub-security-incidents" = {
              rules = {
                "rule-high-severity-only" = {
                  sql_filter = "severity IN ('High', 'Critical')"
                }
              }
            }
          }
        }
      }
    }
  }
}
```

The `examples/minimal` stack is one namespace and one queue on pure defaults;
`examples/complete` exercises the full surface: a sessionful intake queue with duplicate
detection dead-lettering into an audit queue, a topic fanning out through SQL and correlation
filtered subscriptions, and a second namespace demonstrating the SAS path with rules at all
three scopes.

## Upgrading from 5.0.x to 5.1.0

**System-assigned identity.** Every namespace now gets a system-assigned managed identity unless
`identity` is set. An existing namespace that had no identity gets an in-place update that adds one
on the next apply; nothing is replaced. To keep a namespace without one, set
`identity = { type = "None" }` on it:

```hcl
namespaces = {
  "sb-ldo-uks-prd-001" = {
    identity = { type = "None" }
  }
}
```

`identity.type` is now required. `identity = {}`, which gave a system-assigned identity before,
fails the plan: remove the line (unset now means SystemAssigned) or write
`identity = { type = "SystemAssigned" }`. `identity_ids` is a list of strings, as in the other
Libre DevOps modules.

5.1.0 also checks at plan time what the provider or Azure refused at apply: `identity.type` must be
`None`, `SystemAssigned`, `UserAssigned` or `"SystemAssigned, UserAssigned"`; `identity_ids` is
required for a `UserAssigned` type and not allowed for the others; and a `customer_managed_key`
needs a `UserAssigned` identity type, since it reads the key with the user-assigned identity
`customer_managed_key.identity_id`.

## Upgrading from 4.x

Version 5 of this module requires azurerm `>= 5.0.0, < 6.0.0`. azurerm 5 no longer accepts `1.0`
or `1.1` for a namespace's `minimum_tls_version`. The module's default was already `1.2`, so a call
that left it unset is unaffected; a namespace that set `1.0` or `1.1` now fails the plan with a
message saying to use `1.2`, rather than the provider's generic error. azurerm 5's other Service Bus
changes remove deprecated arguments from the data sources only (the resources had moved to
`namespace_id`, `topic_id` and the `*_enabled` names in azurerm 4, as this module already does), so
every other input is unchanged.

azurerm 5 also registers no resource providers by default. The subscription needs
`Microsoft.ServiceBus` registered; list it in the provider's `resource_providers_to_register`, as the
examples do.

## Terraform policy

[`policies`](./policies) holds [Terraform policies](https://developer.hashicorp.com/terraform/policy) for
the resources this module manages. In an HCP Terraform or Terraform Enterprise policy set they check
every plan, whichever module or resource block a resource comes from.

| Policy | Resource | What it asks for |
|--------|----------|------------------|
| `sas_keys_off` | `azurerm_servicebus_namespace` | Set `local_auth_enabled` to false, so that SAS keys stop working and clients sign in with Microsoft Entra ID. Ignore this while a client can only use a key. |
| `network_rules_enforced` | `azurerm_servicebus_namespace` | Set `default_action` to Deny in `network_rule_set`, because Azure ignores `ip_rules` and `network_rules` and lets every network in while it is Allow. |
| `expired_messages_kept` | `azurerm_servicebus_queue` | Set `dead_lettering_on_message_expiration` to true, so that a message that expires goes to the dead-letter queue instead of being dropped. Ignore this if nobody needs expired messages. |
| `expired_messages_kept` | `azurerm_servicebus_subscription` | Set `dead_lettering_on_message_expiration` to true, so that a message that expires goes to the dead-letter queue instead of being dropped. Ignore this if nobody needs expired messages. |

They warn and never stop a run, and the module works the same without them. To use them, copy the
folder at a release tag into the repository behind your policy set, and raise `enforcement_level` on
the ones that should stop a run. They need Terraform 1.17 or later. `just policy` checks them with
[`tfpolicy`](https://developer.hashicorp.com/terraform/policy/install), and the
[Terraform policy standards](https://libredevops.org/docs/documents/terraform-policy-standards) say how
they are written.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | >= 5.0.0, < 6.0.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_azurerm"></a> [azurerm](#provider\_azurerm) | >= 5.0.0, < 6.0.0 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [azurerm_servicebus_namespace.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/servicebus_namespace) | resource |
| [azurerm_servicebus_namespace_authorization_rule.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/servicebus_namespace_authorization_rule) | resource |
| [azurerm_servicebus_namespace_disaster_recovery_config.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/servicebus_namespace_disaster_recovery_config) | resource |
| [azurerm_servicebus_queue.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/servicebus_queue) | resource |
| [azurerm_servicebus_queue_authorization_rule.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/servicebus_queue_authorization_rule) | resource |
| [azurerm_servicebus_subscription.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/servicebus_subscription) | resource |
| [azurerm_servicebus_subscription_rule.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/servicebus_subscription_rule) | resource |
| [azurerm_servicebus_topic.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/servicebus_topic) | resource |
| [azurerm_servicebus_topic_authorization_rule.this](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/servicebus_topic_authorization_rule) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_location"></a> [location](#input\_location) | Azure region for the namespaces. | `string` | n/a | yes |
| <a name="input_namespaces"></a> [namespaces](#input\_namespaces) | Service Bus namespaces keyed by name, each carrying its queues, topics (with subscriptions<br/>and their filter rules), and authorization rules as nested maps keyed by name.<br/><br/>AUTH POSTURE: local\_auth\_enabled defaults to FALSE, so SAS is off and clients authenticate<br/>with Entra ID (grant them the Azure Service Bus Data Sender or Data Receiver role).<br/>Authorization rules (SAS) at any scope require flipping it to true, validated at plan time<br/>so the contradiction cannot deploy.<br/><br/>SKU RULES (validated): Basic is queues only (no topics). capacity and<br/>premium\_messaging\_partitions are Premium only (messaging units 1, 2, 4, 8, or 16;<br/>partitions 1, 2, or 4). express and entity-level partitioning are Basic/Standard only.<br/><br/>IDENTITY: each namespace gets a system-assigned identity unless identity is set.<br/>identity = { type = "None" } leaves a namespace with no identity; UserAssigned or<br/>"SystemAssigned, UserAssigned" take identity\_ids. A customer\_managed\_key needs a UserAssigned<br/>type listing its identity\_id. | <pre>map(object({<br/>    sku  = optional(string, "Standard")<br/>    tags = optional(map(string))<br/><br/>    capacity                     = optional(number)<br/>    premium_messaging_partitions = optional(number)<br/><br/>    local_auth_enabled            = optional(bool, false)<br/>    minimum_tls_version           = optional(string, "1.2")<br/>    public_network_access_enabled = optional(bool, true)<br/><br/>    # Identity. Unset means SystemAssigned; type "None" means no identity.<br/>    identity = optional(object({<br/>      type         = string<br/>      identity_ids = optional(list(string))<br/>    }))<br/><br/>    network_rule_set = optional(object({<br/>      default_action                = optional(string, "Deny")<br/>      public_network_access_enabled = optional(bool, true)<br/>      trusted_services_allowed      = optional(bool, true)<br/>      ip_rules                      = optional(set(string), [])<br/>      network_rules = optional(list(object({<br/>        subnet_id                            = string<br/>        ignore_missing_vnet_service_endpoint = optional(bool, false)<br/>      })), [])<br/>    }))<br/><br/>    customer_managed_key = optional(object({<br/>      key_vault_key_id                  = string<br/>      identity_id                       = string<br/>      infrastructure_encryption_enabled = optional(bool)<br/>    }))<br/><br/>    authorization_rules = optional(map(object({<br/>      listen = optional(bool, false)<br/>      send   = optional(bool, false)<br/>      manage = optional(bool, false)<br/>    })), {})<br/><br/>    queues = optional(map(object({<br/>      status = optional(string, "Active")<br/><br/>      partitioning_enabled = optional(bool, false)<br/>      express_enabled      = optional(bool, false)<br/>      requires_session     = optional(bool, false)<br/><br/>      requires_duplicate_detection            = optional(bool, false)<br/>      duplicate_detection_history_time_window = optional(string)<br/><br/>      lock_duration      = optional(string)<br/>      max_delivery_count = optional(number, 10)<br/><br/>      auto_delete_on_idle                  = optional(string)<br/>      default_message_ttl                  = optional(string)<br/>      dead_lettering_on_message_expiration = optional(bool, true)<br/>      forward_to                           = optional(string)<br/>      forward_dead_lettered_messages_to    = optional(string)<br/><br/>      max_size_in_megabytes         = optional(number)<br/>      max_message_size_in_kilobytes = optional(number)<br/>      batched_operations_enabled    = optional(bool, true)<br/><br/>      authorization_rules = optional(map(object({<br/>        listen = optional(bool, false)<br/>        send   = optional(bool, false)<br/>        manage = optional(bool, false)<br/>      })), {})<br/>    })), {})<br/><br/>    topics = optional(map(object({<br/>      status = optional(string, "Active")<br/><br/>      partitioning_enabled = optional(bool, false)<br/>      express_enabled      = optional(bool, false)<br/>      support_ordering     = optional(bool, false)<br/><br/>      requires_duplicate_detection            = optional(bool, false)<br/>      duplicate_detection_history_time_window = optional(string)<br/><br/>      auto_delete_on_idle           = optional(string)<br/>      default_message_ttl           = optional(string)<br/>      max_size_in_megabytes         = optional(number)<br/>      max_message_size_in_kilobytes = optional(number)<br/>      batched_operations_enabled    = optional(bool, true)<br/><br/>      subscriptions = optional(map(object({<br/>        max_delivery_count = optional(number, 10)<br/>        status             = optional(string, "Active")<br/><br/>        requires_session = optional(bool, false)<br/>        lock_duration    = optional(string)<br/><br/>        auto_delete_on_idle                       = optional(string)<br/>        default_message_ttl                       = optional(string)<br/>        dead_lettering_on_message_expiration      = optional(bool, true)<br/>        dead_lettering_on_filter_evaluation_error = optional(bool, true)<br/>        forward_to                                = optional(string)<br/>        forward_dead_lettered_messages_to         = optional(string)<br/>        batched_operations_enabled                = optional(bool, true)<br/><br/>        rules = optional(map(object({<br/>          filter_type = optional(string, "SqlFilter")<br/>          sql_filter  = optional(string)<br/>          action      = optional(string)<br/><br/>          correlation_filter = optional(object({<br/>            content_type        = optional(string)<br/>            correlation_id      = optional(string)<br/>            label               = optional(string)<br/>            message_id          = optional(string)<br/>            properties          = optional(map(string))<br/>            reply_to            = optional(string)<br/>            reply_to_session_id = optional(string)<br/>            session_id          = optional(string)<br/>            to                  = optional(string)<br/>          }))<br/>        })), {})<br/>      })), {})<br/><br/>      authorization_rules = optional(map(object({<br/>        listen = optional(bool, false)<br/>        send   = optional(bool, false)<br/>        manage = optional(bool, false)<br/>      })), {})<br/>    })), {})<br/><br/>    disaster_recovery_config = optional(object({<br/>      name                        = string<br/>      partner_namespace_id        = string<br/>      alias_authorization_rule_id = optional(string)<br/>    }))<br/>  }))</pre> | `{}` | no |
| <a name="input_resource_group_id"></a> [resource\_group\_id](#input\_resource\_group\_id) | Resource id of the resource group the namespaces are created in. The resource group name and subscription are parsed from this id. | `string` | n/a | yes |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags applied to the namespaces (unless a namespace sets its own). | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_namespace_authorization_rule_ids"></a> [namespace\_authorization\_rule\_ids](#output\_namespace\_authorization\_rule\_ids) | Map of namespace/rule composite key to namespace authorization rule id. |
| <a name="output_namespace_authorization_rule_primary_connection_strings"></a> [namespace\_authorization\_rule\_primary\_connection\_strings](#output\_namespace\_authorization\_rule\_primary\_connection\_strings) | Map of namespace/rule composite key to the rule's primary connection string. |
| <a name="output_namespace_disaster_recovery_config_ids"></a> [namespace\_disaster\_recovery\_config\_ids](#output\_namespace\_disaster\_recovery\_config\_ids) | Map of namespace name to its disaster recovery config id, when one is set. |
| <a name="output_namespace_endpoints"></a> [namespace\_endpoints](#output\_namespace\_endpoints) | Map of namespace name to its service endpoint (sb://...). |
| <a name="output_namespace_identities"></a> [namespace\_identities](#output\_namespace\_identities) | Map of namespace name to its identity { principal\_id, tenant\_id }: the system-assigned identity every namespace has by default, for role assignments (null where identity is None). |
| <a name="output_namespace_ids"></a> [namespace\_ids](#output\_namespace\_ids) | Map of namespace name to its resource id. |
| <a name="output_namespace_ids_zipmap"></a> [namespace\_ids\_zipmap](#output\_namespace\_ids\_zipmap) | Map of namespace name to a { name, id } object, for passing where both are needed together. |
| <a name="output_namespace_names"></a> [namespace\_names](#output\_namespace\_names) | The namespace names. |
| <a name="output_queue_authorization_rule_ids"></a> [queue\_authorization\_rule\_ids](#output\_queue\_authorization\_rule\_ids) | Map of namespace/queue/rule composite key to queue authorization rule id. |
| <a name="output_queue_authorization_rule_primary_connection_strings"></a> [queue\_authorization\_rule\_primary\_connection\_strings](#output\_queue\_authorization\_rule\_primary\_connection\_strings) | Map of namespace/queue/rule composite key to the rule's primary connection string. |
| <a name="output_queue_ids"></a> [queue\_ids](#output\_queue\_ids) | Map of namespace/queue composite key to queue id. |
| <a name="output_queue_ids_zipmap"></a> [queue\_ids\_zipmap](#output\_queue\_ids\_zipmap) | Map of namespace/queue composite key to a { name, id } object, for passing where both are needed together. |
| <a name="output_resource_group_name"></a> [resource\_group\_name](#output\_resource\_group\_name) | Resource group name parsed from resource\_group\_id. |
| <a name="output_subscription_id"></a> [subscription\_id](#output\_subscription\_id) | Subscription id parsed from resource\_group\_id. |
| <a name="output_subscription_ids"></a> [subscription\_ids](#output\_subscription\_ids) | Map of namespace/topic/subscription composite key to subscription id. |
| <a name="output_subscription_rule_ids"></a> [subscription\_rule\_ids](#output\_subscription\_rule\_ids) | Map of namespace/topic/subscription/rule composite key to subscription rule id. |
| <a name="output_tags"></a> [tags](#output\_tags) | The base tags applied to the namespaces. |
| <a name="output_topic_authorization_rule_ids"></a> [topic\_authorization\_rule\_ids](#output\_topic\_authorization\_rule\_ids) | Map of namespace/topic/rule composite key to topic authorization rule id. |
| <a name="output_topic_ids"></a> [topic\_ids](#output\_topic\_ids) | Map of namespace/topic composite key to topic id. |
| <a name="output_topic_ids_zipmap"></a> [topic\_ids\_zipmap](#output\_topic\_ids\_zipmap) | Map of namespace/topic composite key to a { name, id } object, for passing where both are needed together. |
<!-- END_TF_DOCS -->
