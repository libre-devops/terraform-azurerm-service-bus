variable "location" {
  description = "Azure region for the namespaces."
  type        = string
}

variable "namespaces" {
  description = <<-EOT
    Service Bus namespaces keyed by name, each carrying its queues, topics (with subscriptions
    and their filter rules), and authorization rules as nested maps keyed by name.

    AUTH POSTURE: local_auth_enabled defaults to FALSE, so SAS is off and clients authenticate
    with Entra ID (grant them the Azure Service Bus Data Sender or Data Receiver role).
    Authorization rules (SAS) at any scope require flipping it to true, validated at plan time
    so the contradiction cannot deploy.

    SKU RULES (validated): Basic is queues only (no topics). capacity and
    premium_messaging_partitions are Premium only (messaging units 1, 2, 4, 8, or 16;
    partitions 1, 2, or 4). express and entity-level partitioning are Basic/Standard only.

    IDENTITY: each namespace gets a system-assigned identity unless identity is set.
    identity = { type = "None" } leaves a namespace with no identity; UserAssigned or
    "SystemAssigned, UserAssigned" take identity_ids. A customer_managed_key needs a UserAssigned
    type listing its identity_id.
  EOT
  type = map(object({
    sku  = optional(string, "Standard")
    tags = optional(map(string))

    capacity                     = optional(number)
    premium_messaging_partitions = optional(number)

    local_auth_enabled            = optional(bool, false)
    minimum_tls_version           = optional(string, "1.2")
    public_network_access_enabled = optional(bool, true)

    # Identity. Unset means SystemAssigned; type "None" means no identity.
    identity = optional(object({
      type         = string
      identity_ids = optional(list(string))
    }))

    network_rule_set = optional(object({
      default_action                = optional(string, "Deny")
      public_network_access_enabled = optional(bool, true)
      trusted_services_allowed      = optional(bool, true)
      ip_rules                      = optional(set(string), [])
      network_rules = optional(list(object({
        subnet_id                            = string
        ignore_missing_vnet_service_endpoint = optional(bool, false)
      })), [])
    }))

    customer_managed_key = optional(object({
      key_vault_key_id                  = string
      identity_id                       = string
      infrastructure_encryption_enabled = optional(bool)
    }))

    authorization_rules = optional(map(object({
      listen = optional(bool, false)
      send   = optional(bool, false)
      manage = optional(bool, false)
    })), {})

    queues = optional(map(object({
      status = optional(string, "Active")

      partitioning_enabled = optional(bool, false)
      express_enabled      = optional(bool, false)
      requires_session     = optional(bool, false)

      requires_duplicate_detection            = optional(bool, false)
      duplicate_detection_history_time_window = optional(string)

      lock_duration      = optional(string)
      max_delivery_count = optional(number, 10)

      auto_delete_on_idle                  = optional(string)
      default_message_ttl                  = optional(string)
      dead_lettering_on_message_expiration = optional(bool, true)
      forward_to                           = optional(string)
      forward_dead_lettered_messages_to    = optional(string)

      max_size_in_megabytes         = optional(number)
      max_message_size_in_kilobytes = optional(number)
      batched_operations_enabled    = optional(bool, true)

      authorization_rules = optional(map(object({
        listen = optional(bool, false)
        send   = optional(bool, false)
        manage = optional(bool, false)
      })), {})
    })), {})

    topics = optional(map(object({
      status = optional(string, "Active")

      partitioning_enabled = optional(bool, false)
      express_enabled      = optional(bool, false)
      support_ordering     = optional(bool, false)

      requires_duplicate_detection            = optional(bool, false)
      duplicate_detection_history_time_window = optional(string)

      auto_delete_on_idle           = optional(string)
      default_message_ttl           = optional(string)
      max_size_in_megabytes         = optional(number)
      max_message_size_in_kilobytes = optional(number)
      batched_operations_enabled    = optional(bool, true)

      subscriptions = optional(map(object({
        max_delivery_count = optional(number, 10)
        status             = optional(string, "Active")

        requires_session = optional(bool, false)
        lock_duration    = optional(string)

        auto_delete_on_idle                       = optional(string)
        default_message_ttl                       = optional(string)
        dead_lettering_on_message_expiration      = optional(bool, true)
        dead_lettering_on_filter_evaluation_error = optional(bool, true)
        forward_to                                = optional(string)
        forward_dead_lettered_messages_to         = optional(string)
        batched_operations_enabled                = optional(bool, true)

        rules = optional(map(object({
          filter_type = optional(string, "SqlFilter")
          sql_filter  = optional(string)
          action      = optional(string)

          correlation_filter = optional(object({
            content_type        = optional(string)
            correlation_id      = optional(string)
            label               = optional(string)
            message_id          = optional(string)
            properties          = optional(map(string))
            reply_to            = optional(string)
            reply_to_session_id = optional(string)
            session_id          = optional(string)
            to                  = optional(string)
          }))
        })), {})
      })), {})

      authorization_rules = optional(map(object({
        listen = optional(bool, false)
        send   = optional(bool, false)
        manage = optional(bool, false)
      })), {})
    })), {})

    disaster_recovery_config = optional(object({
      name                        = string
      partner_namespace_id        = string
      alias_authorization_rule_id = optional(string)
    }))
  }))
  default = {}

  validation {
    condition     = alltrue([for n in values(var.namespaces) : contains(["Basic", "Standard", "Premium"], n.sku)])
    error_message = "sku must be Basic, Standard, or Premium."
  }

  validation {
    condition = alltrue([
      for n in values(var.namespaces) :
      n.sku == "Premium" ? try(contains([1, 2, 4, 8, 16], n.capacity), false) : n.capacity == null
    ])
    error_message = "capacity is Premium only: 1, 2, 4, 8, or 16 messaging units (leave it unset on Basic/Standard)."
  }

  validation {
    condition = alltrue([
      for n in values(var.namespaces) :
      n.premium_messaging_partitions == null ? true : (n.sku == "Premium" && contains([1, 2, 4], n.premium_messaging_partitions))
    ])
    error_message = "premium_messaging_partitions is Premium only: 1, 2, or 4."
  }

  validation {
    condition     = alltrue([for n in values(var.namespaces) : n.sku != "Basic" || length(n.topics) == 0])
    error_message = "topics need the Standard or Premium sku: Basic is queues only."
  }

  validation {
    condition = alltrue([
      for n in values(var.namespaces) :
      n.sku != "Premium" || alltrue(concat(
        [for q in values(n.queues) : !q.partitioning_enabled && !q.express_enabled],
        [for t in values(n.topics) : !t.partitioning_enabled && !t.express_enabled]
      ))
    ])
    error_message = "entity-level partitioning and express are Basic/Standard features: Premium partitions via premium_messaging_partitions on the namespace."
  }

  validation {
    condition = alltrue(flatten([
      for n in values(var.namespaces) : concat(
        [for r in values(n.authorization_rules) : !r.manage || (r.listen && r.send)],
        [for q in values(n.queues) : [for r in values(q.authorization_rules) : !r.manage || (r.listen && r.send)]],
        [for t in values(n.topics) : [for r in values(t.authorization_rules) : !r.manage || (r.listen && r.send)]]
      )
    ]))
    error_message = "an authorization rule with manage = true must also set listen = true and send = true (Azure requires it)."
  }

  validation {
    condition = alltrue([
      for n in values(var.namespaces) :
      n.local_auth_enabled || (
        length(n.authorization_rules) == 0 &&
        alltrue([for q in values(n.queues) : length(q.authorization_rules) == 0]) &&
        alltrue([for t in values(n.topics) : length(t.authorization_rules) == 0])
      )
    ])
    error_message = "authorization rules are SAS credentials: they require local_auth_enabled = true on their namespace (the default is false, Entra ID only)."
  }

  validation {
    condition = alltrue(flatten([
      for n in values(var.namespaces) : [
        for t in values(n.topics) : [
          for sub in values(t.subscriptions) : [
            for r in values(sub.rules) :
            r.filter_type == "SqlFilter" ? r.sql_filter != null : (r.filter_type == "CorrelationFilter" && r.correlation_filter != null)
          ]
        ]
      ]
    ]))
    error_message = "subscription rules are SqlFilter with sql_filter set, or CorrelationFilter with a correlation_filter object."
  }

  validation {
    condition = alltrue([
      for n in values(var.namespaces) :
      n.identity == null || contains(["None", "SystemAssigned", "UserAssigned", "SystemAssigned, UserAssigned"], try(n.identity.type, ""))
    ])
    error_message = "identity.type must be None, SystemAssigned, UserAssigned or \"SystemAssigned, UserAssigned\" (leave identity unset for SystemAssigned)."
  }

  validation {
    condition = alltrue([
      for n in values(var.namespaces) : n.identity == null ? true : (
        strcontains(try(n.identity.type, ""), "UserAssigned") ? length(coalesce(try(n.identity.identity_ids, null), [])) > 0 : length(coalesce(try(n.identity.identity_ids, null), [])) == 0
      )
    ])
    error_message = "identity_ids is required for a UserAssigned identity type and not allowed for None or SystemAssigned."
  }

  # customer_managed_key.identity_id is a user-assigned identity, and an unset identity now gives
  # SystemAssigned alone, so the namespace must list user-assigned identities.
  validation {
    condition     = alltrue([for n in values(var.namespaces) : n.customer_managed_key == null || strcontains(try(n.identity.type, ""), "UserAssigned")])
    error_message = "a customer managed key reads the key with the user-assigned identity customer_managed_key.identity_id: set identity with type UserAssigned or \"SystemAssigned, UserAssigned\" and list that identity in identity_ids."
  }

  validation {
    condition = alltrue([
      for n in values(var.namespaces) :
      n.network_rule_set == null ? true : contains(["Allow", "Deny"], n.network_rule_set.default_action)
    ])
    error_message = "network_rule_set default_action must be Allow or Deny."
  }

  validation {
    condition = alltrue([
      for n in values(var.namespaces) :
      n.network_rule_set == null || n.sku == "Premium"
    ])
    error_message = "network_rule_set (IP and virtual network rules) is a Premium sku feature on Service Bus."
  }

  # azurerm 5 no longer accepts TLS 1.0 or 1.1 on a namespace; say so here rather than leave a 4.x
  # value to the provider's generic error.
  validation {
    condition = alltrue([
      for n in values(var.namespaces) : !contains(["1.0", "1.1"], coalesce(n.minimum_tls_version, "1.2"))
    ])
    error_message = "minimum_tls_version 1.0 and 1.1 are not accepted from 5.0.0 (azurerm 5 removed them): use \"1.2\", the default."
  }
}

variable "resource_group_id" {
  description = "Resource id of the resource group the namespaces are created in. The resource group name and subscription are parsed from this id."
  type        = string

  validation {
    condition     = try(provider::azurerm::parse_resource_id(var.resource_group_id).resource_type, "") == "resourceGroups"
    error_message = "resource_group_id must be a resource group resource id."
  }
}

variable "tags" {
  description = "Tags applied to the namespaces (unless a namespace sets its own)."
  type        = map(string)
  default     = {}
}
