# Plan-time tests for the module. The provider is mocked, so no credentials, no features block,
# and no cloud calls are needed:
#   terraform init -backend=false && terraform test

mock_provider "azurerm" {}

variables {
  resource_group_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-01"
  location          = "uksouth"
  tags              = { Environment = "tst" }

  namespaces = {
    "sb-ldo-uks-tst-01" = {
      queues = {
        "sbq-incident-intake" = {
          requires_session = true
          lock_duration    = "PT1M"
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
                  sql_filter = "severity = 'High' OR severity = 'Critical'"
                }
                "rule-correlated-replies" = {
                  filter_type = "CorrelationFilter"

                  correlation_filter = {
                    label = "incident-reply"
                  }
                }
              }
            }

            "sbtsub-audit-fanout" = {}
          }
        }
      }
    }

    "sb-ldo-uks-tst-02" = {
      local_auth_enabled = true
      tags               = { Team = "platform" }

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
    }
  }
}

# Defaults: Standard sku, Entra ID only, TLS 1.2, queues dead-lettering on expiry with ten
# deliveries, subscriptions likewise.
run "sensible_defaults" {
  command = plan

  assert {
    condition     = azurerm_servicebus_namespace.this["sb-ldo-uks-tst-01"].sku == "Standard"
    error_message = "Namespaces should default to the Standard sku."
  }

  assert {
    condition     = azurerm_servicebus_namespace.this["sb-ldo-uks-tst-01"].local_auth_enabled == false
    error_message = "Local (SAS) authentication should be off by default: Entra ID is the posture."
  }

  assert {
    condition     = azurerm_servicebus_namespace.this["sb-ldo-uks-tst-01"].minimum_tls_version == "1.2"
    error_message = "Minimum TLS should default to 1.2."
  }

  assert {
    condition     = azurerm_servicebus_queue.this["sb-ldo-uks-tst-01/sbq-incident-intake"].max_delivery_count == 10
    error_message = "Queues should default to ten delivery attempts."
  }

  assert {
    condition     = azurerm_servicebus_queue.this["sb-ldo-uks-tst-01/sbq-incident-intake"].dead_lettering_on_message_expiration == true
    error_message = "Queues should dead-letter expired messages by default."
  }

  assert {
    condition     = azurerm_servicebus_subscription.this["sb-ldo-uks-tst-01/sbt-platform-events/sbtsub-security-incidents"].max_delivery_count == 5
    error_message = "Subscription max delivery count should pass through."
  }

  assert {
    condition     = azurerm_servicebus_namespace.this["sb-ldo-uks-tst-01"].resource_group_name == "rg-ldo-uks-tst-01"
    error_message = "The resource group name should be parsed from resource_group_id."
  }

  # The fixtures intentionally trip both informational checks (one namespace runs SAS, one
  # subscription is unfiltered fan-out), which proves them.
  expect_failures = [check.local_auth_is_visible, check.unfiltered_subscriptions_are_visible]
}

# Tags: module tags apply unless the namespace sets its own.
run "tags_fall_back_to_module_tags" {
  command = plan

  assert {
    condition     = azurerm_servicebus_namespace.this["sb-ldo-uks-tst-01"].tags["Environment"] == "tst"
    error_message = "Namespaces without their own tags should inherit the module tags."
  }

  assert {
    condition     = azurerm_servicebus_namespace.this["sb-ldo-uks-tst-02"].tags["Team"] == "platform" && !contains(keys(azurerm_servicebus_namespace.this["sb-ldo-uks-tst-02"].tags), "Environment")
    error_message = "Namespaces with their own tags should keep them, not merge the module tags."
  }

  expect_failures = [check.local_auth_is_visible, check.unfiltered_subscriptions_are_visible]
}

# Nested rendering: four-level composite keys, both filter styles, sessions, ordering, and
# authorization rules at namespace and queue scope.
run "nested_resources_render" {
  command = plan

  assert {
    condition     = azurerm_servicebus_subscription_rule.this["sb-ldo-uks-tst-01/sbt-platform-events/sbtsub-security-incidents/rule-high-severity-only"].sql_filter == "severity = 'High' OR severity = 'Critical'"
    error_message = "SQL filter rules should flatten onto namespace/topic/subscription/rule composite keys."
  }

  assert {
    condition     = tolist(azurerm_servicebus_subscription_rule.this["sb-ldo-uks-tst-01/sbt-platform-events/sbtsub-security-incidents/rule-correlated-replies"].correlation_filter)[0].label == "incident-reply"
    error_message = "Correlation filter rules should render their filter object."
  }

  assert {
    condition     = azurerm_servicebus_queue.this["sb-ldo-uks-tst-01/sbq-incident-intake"].requires_session == true
    error_message = "Queue session support should pass through."
  }

  assert {
    condition     = azurerm_servicebus_topic.this["sb-ldo-uks-tst-01/sbt-platform-events"].support_ordering == true
    error_message = "Topic ordering should pass through."
  }

  assert {
    condition     = tolist(azurerm_servicebus_namespace.this["sb-ldo-uks-tst-01"].identity)[0].type == "SystemAssigned"
    error_message = "A namespace without identity should get a system-assigned identity."
  }

  assert {
    condition     = azurerm_servicebus_namespace_authorization_rule.this["sb-ldo-uks-tst-02/rule-legacy-sender"].send == true
    error_message = "Namespace authorization rules should carry only the rights asked for."
  }

  assert {
    condition     = azurerm_servicebus_queue_authorization_rule.this["sb-ldo-uks-tst-02/sbq-legacy-intake/rule-intake-listener"].listen == true
    error_message = "Queue authorization rules should flatten onto namespace/queue/rule composite keys."
  }

  expect_failures = [check.local_auth_is_visible, check.unfiltered_subscriptions_are_visible]
}

# Validation: topics on Basic are rejected before Azure rejects them.
run "basic_sku_topics_are_rejected" {
  command = plan

  variables {
    namespaces = {
      "sb-ldo-uks-tst-03" = {
        sku = "Basic"

        topics = {
          "sbt-not-allowed" = {}
        }
      }
    }
  }

  expect_failures = [var.namespaces]
}

# Validation: capacity outside Premium is rejected.
run "capacity_on_standard_is_rejected" {
  command = plan

  variables {
    namespaces = {
      "sb-ldo-uks-tst-03" = {
        capacity = 2
      }
    }
  }

  expect_failures = [var.namespaces]
}

# Validation: SAS rules on an Entra-only namespace are a contradiction.
run "auth_rules_without_local_auth_are_rejected" {
  command = plan

  variables {
    namespaces = {
      "sb-ldo-uks-tst-03" = {
        queues = {
          "sbq-orphaned" = {
            authorization_rules = {
              "rule-orphaned-sas" = { listen = true }
            }
          }
        }
      }
    }
  }

  expect_failures = [var.namespaces]
}

# Validation: manage requires listen and send.
run "manage_without_listen_send_is_rejected" {
  command = plan

  variables {
    namespaces = {
      "sb-ldo-uks-tst-03" = {
        local_auth_enabled = true

        authorization_rules = {
          "rule-manage-only" = { manage = true }
        }
      }
    }
  }

  expect_failures = [var.namespaces]
}

# Validation: a CorrelationFilter rule needs its correlation_filter object.
run "correlation_filter_without_object_is_rejected" {
  command = plan

  variables {
    namespaces = {
      "sb-ldo-uks-tst-03" = {
        topics = {
          "sbt-events" = {
            subscriptions = {
              "sbtsub-broken" = {
                rules = {
                  "rule-no-filter" = { filter_type = "CorrelationFilter" }
                }
              }
            }
          }
        }
      }
    }
  }

  expect_failures = [var.namespaces]
}

# Validation: entity partitioning on Premium is rejected.
run "premium_entity_partitioning_is_rejected" {
  command = plan

  variables {
    namespaces = {
      "sb-ldo-uks-tst-03" = {
        sku      = "Premium"
        capacity = 1

        queues = {
          "sbq-partitioned" = { partitioning_enabled = true }
        }
      }
    }
  }

  expect_failures = [var.namespaces]
}

# Validation: network rule sets are Premium only on Service Bus.
run "network_rules_on_standard_are_rejected" {
  command = plan

  variables {
    namespaces = {
      "sb-ldo-uks-tst-03" = {
        network_rule_set = {
          ip_rules = ["203.0.113.0/24"]
        }
      }
    }
  }

  expect_failures = [var.namespaces]
}

# azurerm 5 dropped TLS 1.0 and 1.1 on namespaces: a 4.x value fails the plan with the module's
# message instead of the provider's.
run "tls_below_1_2_is_rejected" {
  command = plan

  variables {
    namespaces = {
      "sb-ldo-uks-tst-04" = {
        minimum_tls_version = "1.1"
      }
    }
  }

  expect_failures = [var.namespaces]
}

# Every namespace gets a system-assigned identity unless the caller says otherwise.
run "identity_none_omits_the_identity_block" {
  command = plan

  variables {
    namespaces = {
      "sb-ldo-uks-tst-01" = { identity = { type = "None" } }
    }
  }

  assert {
    condition     = length(azurerm_servicebus_namespace.this["sb-ldo-uks-tst-01"].identity) == 0
    error_message = "identity = { type = \"None\" } should omit the identity block."
  }
}

run "user_assigned_identity_passes_through" {
  command = plan

  variables {
    namespaces = {
      "sb-ldo-uks-tst-01" = {
        identity = { type = "UserAssigned", identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-01/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-ldo-uks-tst-01"] }
      }
    }
  }

  assert {
    condition     = one(azurerm_servicebus_namespace.this["sb-ldo-uks-tst-01"].identity).type == "UserAssigned" && length(one(azurerm_servicebus_namespace.this["sb-ldo-uks-tst-01"].identity).identity_ids) == 1
    error_message = "A caller's UserAssigned identity should reach the namespace unchanged."
  }
}

run "rejects_an_unknown_identity_type" {
  command = plan

  variables {
    namespaces = {
      "sb-ldo-uks-tst-01" = { identity = { type = "Systemassigned" } }
    }
  }

  expect_failures = [var.namespaces]
}

run "rejects_user_assigned_identity_without_identity_ids" {
  command = plan

  variables {
    namespaces = {
      "sb-ldo-uks-tst-01" = { identity = { type = "UserAssigned" } }
    }
  }

  expect_failures = [var.namespaces]
}

# The key is read with a user-assigned identity, which the default SystemAssigned does not give.
run "rejects_a_customer_managed_key_without_a_user_assigned_identity" {
  command = plan

  variables {
    namespaces = {
      "sb-ldo-uks-tst-01" = {
        sku      = "Premium"
        capacity = 1
        customer_managed_key = {
          key_vault_key_id = "https://kv-ldo-uks-tst-01.vault.azure.net/keys/sb-cmk/0000000000000000"
          identity_id      = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-01/providers/Microsoft.ManagedIdentity/userAssignedIdentities/id-ldo-uks-tst-01"
        }
      }
    }
  }

  expect_failures = [var.namespaces]
}
