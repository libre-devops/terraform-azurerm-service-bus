# The safe defaults of this module's Service Bus namespaces, queues and subscriptions. In an HCP Terraform or
# Terraform Enterprise policy set they check every azurerm_servicebus_namespace, azurerm_servicebus_queue and
# azurerm_servicebus_subscription in a plan, whichever module or resource block it comes from.
policy {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 5.0.0, < 6.0.0"
    }
  }
}

resource_policy "azurerm_servicebus_namespace" "sas_keys_off" {
  enforcement_level = "advisory"

  enforce {
    condition     = attrs.local_auth_enabled == false
    error_message = "Set local_auth_enabled to false, so that SAS keys stop working and clients sign in with Microsoft Entra ID. Ignore this while a client can only use a key."
  }
}

resource_policy "azurerm_servicebus_namespace" "network_rules_enforced" {
  enforcement_level = "advisory"

  locals {
    public_access_off = attrs.public_network_access_enabled == false

    # Rule sets that list somebody. Azure fills in network_rule_set when it is left out, so a plan may
    # not know it yet.
    actions_with_rules = [
      for rule_set in attrs.network_rule_set : rule_set.default_action
      if(rule_set.ip_rules != null ? core::length(rule_set.ip_rules) > 0 : false) || core::length(rule_set.network_rules) > 0
    ]
  }

  enforce {
    condition     = core::anytrue([local.public_access_off, core::alltrue([for action in local.actions_with_rules : action == "Deny"])])
    error_message = "Set default_action to Deny in network_rule_set, because Azure ignores ip_rules and network_rules and lets every network in while it is Allow."
  }
}

resource_policy "azurerm_servicebus_queue" "expired_messages_kept" {
  enforcement_level = "advisory"

  enforce {
    condition     = attrs.dead_lettering_on_message_expiration == true
    error_message = "Set dead_lettering_on_message_expiration to true, so that a message that expires goes to the dead-letter queue instead of being dropped. Ignore this if nobody needs expired messages."
  }
}

resource_policy "azurerm_servicebus_subscription" "expired_messages_kept" {
  enforcement_level = "advisory"

  enforce {
    condition     = attrs.dead_lettering_on_message_expiration == true
    error_message = "Set dead_lettering_on_message_expiration to true, so that a message that expires goes to the dead-letter queue instead of being dropped. Ignore this if nobody needs expired messages."
  }
}
