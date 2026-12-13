<!--
  Header for the complete example README. Edit this file, then run `just docs`
  (or ./Sort-LdoTerraform.ps1 -IncludeExamples) to regenerate the section between the markers.
  The example's main.tf is embedded into the README automatically (see .terraform-docs.yml).
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="200">
    </picture>
  </a>
</div>

# Complete example

Exercises the full surface across two namespaces. The first is the Entra-only posture (the
default): a sessionful intake queue that dead-letters into an audit queue, and a topic fanning
out to filtered subscriptions (one SQL filter with an action, one correlation filter, and one
deliberate unfiltered fan-out that the unfiltered_subscriptions check surfaces at plan time).
The second demonstrates the SAS path for clients that cannot do Entra ID: local auth flipped on
(the module validates the contradiction otherwise) with authorization rules at namespace, queue,
and topic scope. The environment comes from the Terraform workspace (`terraform.workspace`), not
a variable. Run it with `just e2e complete`, which applies the stack then always destroys it.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)

<!-- BEGIN_TF_DOCS -->
## Example configuration

```hcl
locals {
  location = lookup(var.regions, var.loc, "uksouth")
  rg_name  = "rg-${var.short}-${var.loc}-${terraform.workspace}-002"
  sb_main  = "sb-${var.short}-${var.loc}-${terraform.workspace}-002"
  sb_sas   = "sb-${var.short}-${var.loc}-${terraform.workspace}-003"
}

module "tags" {
  source  = "libre-devops/tags/azurerm"
  version = "~> 4.0"

  cost_centre     = "1888/67"
  owner           = "platform@example.com"
  deployed_branch = var.deployed_branch
  deployed_repo   = var.deployed_repo
  additional_tags = { Application = "terraform-azurerm-service-bus" }
}

module "rg" {
  source  = "libre-devops/rg/azurerm"
  version = "~> 5.0"

  resource_groups = [{ name = local.rg_name, location = local.location, tags = module.tags.tags }]
}

# Complete call: the full surface across two namespaces. The first is the Entra-only posture
# (the default) with a sessionful intake queue that dead-letters into an audit queue, and a
# topic fanning out to filtered subscriptions (one SQL filter with an action, one correlation
# filter, one deliberate unfiltered fan-out that the check surfaces). The second demonstrates
# the SAS path for clients that cannot do Entra ID: local auth flipped on (the module validates
# the contradiction otherwise) with rules at namespace, queue, and topic scope.
module "service_bus" {
  source = "../../"

  resource_group_id = module.rg.ids[local.rg_name]
  location          = local.location
  tags              = module.tags.tags

  namespaces = {
    (local.sb_main) = {
      sku = "Standard"

      identity = {}

      queues = {
        "sbq-incident-intake" = {
          requires_session   = true
          lock_duration      = "PT1M"
          max_delivery_count = 5

          requires_duplicate_detection            = true
          duplicate_detection_history_time_window = "PT10M"

          forward_dead_lettered_messages_to = "sbq-incident-deadletter-audit"
        }

        "sbq-incident-deadletter-audit" = {
          default_message_ttl = "P7D"
        }
      }

      topics = {
        "sbt-platform-events" = {
          support_ordering = true

          subscriptions = {
            "sbtsub-security-incidents" = {
              max_delivery_count = 5

              rules = {
                "rule-high-severity-only" = {
                  sql_filter = "severity IN ('High', 'Critical')"
                  action     = "SET routedBy = 'rule-high-severity-only'"
                }
              }
            }

            "sbtsub-incident-replies" = {
              rules = {
                "rule-correlated-replies" = {
                  filter_type = "CorrelationFilter"

                  correlation_filter = {
                    label = "incident-reply"
                  }
                }
              }
            }

            # Unfiltered on purpose: audit receives everything; the
            # unfiltered_subscriptions_are_visible check surfaces it.
            "sbtsub-audit-fanout" = {
              forward_dead_lettered_messages_to = "sbq-incident-deadletter-audit"
            }
          }
        }
      }
    }

    (local.sb_sas) = {
      local_auth_enabled = true

      authorization_rules = {
        "rule-legacy-sender" = { send = true }
      }

      queues = {
        "sbq-legacy-intake" = {
          authorization_rules = {
            "rule-intake-listener" = { listen = true }
          }
        }
      }

      topics = {
        "sbt-legacy-events" = {
          authorization_rules = {
            "rule-events-publisher" = { send = true }
          }
        }
      }
    }
  }
}
```

## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | >= 5.0.0, < 6.0.0 |

## Providers

No providers.

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_rg"></a> [rg](#module\_rg) | libre-devops/rg/azurerm | ~> 5.0 |
| <a name="module_service_bus"></a> [service\_bus](#module\_service\_bus) | ../../ | n/a |
| <a name="module_tags"></a> [tags](#module\_tags) | libre-devops/tags/azurerm | ~> 4.0 |

## Resources

No resources.

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_deployed_branch"></a> [deployed\_branch](#input\_deployed\_branch) | Git branch the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_branch. | `string` | `""` | no |
| <a name="input_deployed_repo"></a> [deployed\_repo](#input\_deployed\_repo) | Repository URL the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_repo. | `string` | `""` | no |
| <a name="input_loc"></a> [loc](#input\_loc) | Outfix: short Azure region code used in resource names (for example uks). | `string` | `"uks"` | no |
| <a name="input_regions"></a> [regions](#input\_regions) | Map of short region codes to Azure region slugs. | `map(string)` | <pre>{<br/>  "eus": "eastus",<br/>  "euw": "westeurope",<br/>  "uks": "uksouth",<br/>  "ukw": "ukwest"<br/>}</pre> | no |
| <a name="input_short"></a> [short](#input\_short) | Infix: short product code used in resource names. | `string` | `"ldo"` | no |

## Outputs

No outputs.
<!-- END_TF_DOCS -->
