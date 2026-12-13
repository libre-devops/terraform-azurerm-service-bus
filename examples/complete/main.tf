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
