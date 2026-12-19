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
