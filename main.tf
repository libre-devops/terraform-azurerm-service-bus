# Service Bus namespaces keyed by name, with queues, topics, subscriptions, filter rules, and
# authorization rules nested per namespace. Nested resources flatten onto composite keys
# ("namespace/queue", "namespace/topic/subscription/rule") so everything stays plan-known and
# addressable. The resource group is passed by id and parsed.
locals {
  rg      = provider::azurerm::parse_resource_id(var.resource_group_id)
  rg_name = local.rg.resource_group_name

  # System-assigned unless the caller says otherwise: identity = { type = "None" } opts out.
  identities = {
    for k, n in var.namespaces : k => (
      n.identity == null ? { type = "SystemAssigned", identity_ids = tolist(null) } :
      n.identity.type == "None" ? null : n.identity
    )
  }

  queues = {
    for pair in flatten([
      for ns_name, ns in var.namespaces : [
        for q_name, q in ns.queues : {
          key     = "${ns_name}/${q_name}"
          ns_name = ns_name
          q_name  = q_name
          q       = q
        }
      ]
    ]) : pair.key => pair
  }

  topics = {
    for pair in flatten([
      for ns_name, ns in var.namespaces : [
        for t_name, t in ns.topics : {
          key     = "${ns_name}/${t_name}"
          ns_name = ns_name
          t_name  = t_name
          t       = t
        }
      ]
    ]) : pair.key => pair
  }

  subscriptions = {
    for pair in flatten([
      for ns_name, ns in var.namespaces : [
        for t_name, t in ns.topics : [
          for s_name, s in t.subscriptions : {
            key     = "${ns_name}/${t_name}/${s_name}"
            ns_name = ns_name
            t_name  = t_name
            s_name  = s_name
            s       = s
          }
        ]
      ]
    ]) : pair.key => pair
  }

  subscription_rules = {
    for pair in flatten([
      for ns_name, ns in var.namespaces : [
        for t_name, t in ns.topics : [
          for s_name, s in t.subscriptions : [
            for r_name, r in s.rules : {
              key     = "${ns_name}/${t_name}/${s_name}/${r_name}"
              sub_key = "${ns_name}/${t_name}/${s_name}"
              r_name  = r_name
              r       = r
            }
          ]
        ]
      ]
    ]) : pair.key => pair
  }

  namespace_authorization_rules = {
    for pair in flatten([
      for ns_name, ns in var.namespaces : [
        for rule_name, rule in ns.authorization_rules : {
          key       = "${ns_name}/${rule_name}"
          ns_name   = ns_name
          rule_name = rule_name
          rule      = rule
        }
      ]
    ]) : pair.key => pair
  }

  queue_authorization_rules = {
    for pair in flatten([
      for ns_name, ns in var.namespaces : [
        for q_name, q in ns.queues : [
          for rule_name, rule in q.authorization_rules : {
            key       = "${ns_name}/${q_name}/${rule_name}"
            queue_key = "${ns_name}/${q_name}"
            rule_name = rule_name
            rule      = rule
          }
        ]
      ]
    ]) : pair.key => pair
  }

  topic_authorization_rules = {
    for pair in flatten([
      for ns_name, ns in var.namespaces : [
        for t_name, t in ns.topics : [
          for rule_name, rule in t.authorization_rules : {
            key       = "${ns_name}/${t_name}/${rule_name}"
            topic_key = "${ns_name}/${t_name}"
            rule_name = rule_name
            rule      = rule
          }
        ]
      ]
    ]) : pair.key => pair
  }
}

resource "azurerm_servicebus_namespace" "this" {
  for_each = var.namespaces

  resource_group_name = local.rg_name
  location            = var.location
  tags                = each.value.tags != null ? each.value.tags : var.tags

  name = each.key
  sku  = each.value.sku

  capacity                     = each.value.capacity
  premium_messaging_partitions = each.value.premium_messaging_partitions

  local_auth_enabled            = each.value.local_auth_enabled
  minimum_tls_version           = each.value.minimum_tls_version
  public_network_access_enabled = each.value.public_network_access_enabled

  dynamic "identity" {
    for_each = local.identities[each.key] == null ? [] : [local.identities[each.key]]

    content {
      type         = identity.value.type
      identity_ids = identity.value.identity_ids
    }
  }

  dynamic "network_rule_set" {
    for_each = each.value.network_rule_set != null ? [each.value.network_rule_set] : []

    content {
      default_action                = network_rule_set.value.default_action
      public_network_access_enabled = network_rule_set.value.public_network_access_enabled
      trusted_services_allowed      = network_rule_set.value.trusted_services_allowed
      ip_rules                      = network_rule_set.value.ip_rules

      dynamic "network_rules" {
        for_each = network_rule_set.value.network_rules

        content {
          subnet_id                            = network_rules.value.subnet_id
          ignore_missing_vnet_service_endpoint = network_rules.value.ignore_missing_vnet_service_endpoint
        }
      }
    }
  }

  dynamic "customer_managed_key" {
    for_each = each.value.customer_managed_key != null ? [each.value.customer_managed_key] : []

    content {
      key_vault_key_id                  = customer_managed_key.value.key_vault_key_id
      identity_id                       = customer_managed_key.value.identity_id
      infrastructure_encryption_enabled = customer_managed_key.value.infrastructure_encryption_enabled
    }
  }
}

resource "azurerm_servicebus_queue" "this" {
  for_each = local.queues

  namespace_id = azurerm_servicebus_namespace.this[each.value.ns_name].id

  name   = each.value.q_name
  status = each.value.q.status

  partitioning_enabled = each.value.q.partitioning_enabled
  express_enabled      = each.value.q.express_enabled
  requires_session     = each.value.q.requires_session

  requires_duplicate_detection            = each.value.q.requires_duplicate_detection
  duplicate_detection_history_time_window = each.value.q.duplicate_detection_history_time_window

  lock_duration      = each.value.q.lock_duration
  max_delivery_count = each.value.q.max_delivery_count

  auto_delete_on_idle                  = each.value.q.auto_delete_on_idle
  default_message_ttl                  = each.value.q.default_message_ttl
  dead_lettering_on_message_expiration = each.value.q.dead_lettering_on_message_expiration
  forward_to                           = each.value.q.forward_to
  forward_dead_lettered_messages_to    = each.value.q.forward_dead_lettered_messages_to

  max_size_in_megabytes         = each.value.q.max_size_in_megabytes
  max_message_size_in_kilobytes = each.value.q.max_message_size_in_kilobytes
  batched_operations_enabled    = each.value.q.batched_operations_enabled
}

resource "azurerm_servicebus_topic" "this" {
  for_each = local.topics

  namespace_id = azurerm_servicebus_namespace.this[each.value.ns_name].id

  name   = each.value.t_name
  status = each.value.t.status

  partitioning_enabled = each.value.t.partitioning_enabled
  express_enabled      = each.value.t.express_enabled
  support_ordering     = each.value.t.support_ordering

  requires_duplicate_detection            = each.value.t.requires_duplicate_detection
  duplicate_detection_history_time_window = each.value.t.duplicate_detection_history_time_window

  auto_delete_on_idle           = each.value.t.auto_delete_on_idle
  default_message_ttl           = each.value.t.default_message_ttl
  max_size_in_megabytes         = each.value.t.max_size_in_megabytes
  max_message_size_in_kilobytes = each.value.t.max_message_size_in_kilobytes
  batched_operations_enabled    = each.value.t.batched_operations_enabled
}

resource "azurerm_servicebus_subscription" "this" {
  for_each = local.subscriptions

  topic_id = azurerm_servicebus_topic.this["${each.value.ns_name}/${each.value.t_name}"].id

  name               = each.value.s_name
  max_delivery_count = each.value.s.max_delivery_count
  status             = each.value.s.status

  requires_session = each.value.s.requires_session
  lock_duration    = each.value.s.lock_duration

  auto_delete_on_idle                       = each.value.s.auto_delete_on_idle
  default_message_ttl                       = each.value.s.default_message_ttl
  dead_lettering_on_message_expiration      = each.value.s.dead_lettering_on_message_expiration
  dead_lettering_on_filter_evaluation_error = each.value.s.dead_lettering_on_filter_evaluation_error
  forward_to                                = each.value.s.forward_to
  forward_dead_lettered_messages_to         = each.value.s.forward_dead_lettered_messages_to
  batched_operations_enabled                = each.value.s.batched_operations_enabled
}

resource "azurerm_servicebus_subscription_rule" "this" {
  for_each = local.subscription_rules

  subscription_id = azurerm_servicebus_subscription.this[each.value.sub_key].id

  name        = each.value.r_name
  filter_type = each.value.r.filter_type
  sql_filter  = each.value.r.sql_filter
  action      = each.value.r.action

  dynamic "correlation_filter" {
    for_each = each.value.r.correlation_filter != null ? [each.value.r.correlation_filter] : []

    content {
      content_type        = correlation_filter.value.content_type
      correlation_id      = correlation_filter.value.correlation_id
      label               = correlation_filter.value.label
      message_id          = correlation_filter.value.message_id
      properties          = correlation_filter.value.properties
      reply_to            = correlation_filter.value.reply_to
      reply_to_session_id = correlation_filter.value.reply_to_session_id
      session_id          = correlation_filter.value.session_id
      to                  = correlation_filter.value.to
    }
  }
}

resource "azurerm_servicebus_namespace_authorization_rule" "this" {
  for_each = local.namespace_authorization_rules

  namespace_id = azurerm_servicebus_namespace.this[each.value.ns_name].id

  name   = each.value.rule_name
  listen = each.value.rule.listen
  send   = each.value.rule.send
  manage = each.value.rule.manage
}

resource "azurerm_servicebus_queue_authorization_rule" "this" {
  for_each = local.queue_authorization_rules

  queue_id = azurerm_servicebus_queue.this[each.value.queue_key].id

  name   = each.value.rule_name
  listen = each.value.rule.listen
  send   = each.value.rule.send
  manage = each.value.rule.manage
}

resource "azurerm_servicebus_topic_authorization_rule" "this" {
  for_each = local.topic_authorization_rules

  topic_id = azurerm_servicebus_topic.this[each.value.topic_key].id

  name   = each.value.rule_name
  listen = each.value.rule.listen
  send   = each.value.rule.send
  manage = each.value.rule.manage
}

resource "azurerm_servicebus_namespace_disaster_recovery_config" "this" {
  for_each = { for k, v in var.namespaces : k => v.disaster_recovery_config if v.disaster_recovery_config != null }

  primary_namespace_id = azurerm_servicebus_namespace.this[each.key].id

  name                        = each.value.name
  partner_namespace_id        = each.value.partner_namespace_id
  alias_authorization_rule_id = each.value.alias_authorization_rule_id
}
