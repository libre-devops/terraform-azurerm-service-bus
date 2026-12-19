output "namespace_authorization_rule_ids" {
  description = "Map of namespace/rule composite key to namespace authorization rule id."
  value       = { for k, v in azurerm_servicebus_namespace_authorization_rule.this : k => v.id }
}

output "namespace_authorization_rule_primary_connection_strings" {
  description = "Map of namespace/rule composite key to the rule's primary connection string."
  value       = { for k, v in azurerm_servicebus_namespace_authorization_rule.this : k => v.primary_connection_string }
  sensitive   = true
}

output "namespace_disaster_recovery_config_ids" {
  description = "Map of namespace name to its disaster recovery config id, when one is set."
  value       = { for k, v in azurerm_servicebus_namespace_disaster_recovery_config.this : k => v.id }
}

output "namespace_endpoints" {
  description = "Map of namespace name to its service endpoint (sb://...)."
  value       = { for k, v in azurerm_servicebus_namespace.this : k => v.endpoint }
}

output "namespace_identities" {
  description = "Map of namespace name to its identity { principal_id, tenant_id }: the system-assigned identity every namespace has by default, for role assignments (null where identity is None)."
  value = {
    for k, v in azurerm_servicebus_namespace.this : k => try({
      principal_id = v.identity[0].principal_id
      tenant_id    = v.identity[0].tenant_id
    }, null)
  }
}

output "namespace_ids" {
  description = "Map of namespace name to its resource id."
  value       = { for k, v in azurerm_servicebus_namespace.this : k => v.id }
}

output "namespace_ids_zipmap" {
  description = "Map of namespace name to a { name, id } object, for passing where both are needed together."
  value       = { for k, v in azurerm_servicebus_namespace.this : k => { name = v.name, id = v.id } }
}

output "namespace_names" {
  description = "The namespace names."
  value       = keys(azurerm_servicebus_namespace.this)
}

output "queue_authorization_rule_ids" {
  description = "Map of namespace/queue/rule composite key to queue authorization rule id."
  value       = { for k, v in azurerm_servicebus_queue_authorization_rule.this : k => v.id }
}

output "queue_authorization_rule_primary_connection_strings" {
  description = "Map of namespace/queue/rule composite key to the rule's primary connection string."
  value       = { for k, v in azurerm_servicebus_queue_authorization_rule.this : k => v.primary_connection_string }
  sensitive   = true
}

output "queue_ids" {
  description = "Map of namespace/queue composite key to queue id."
  value       = { for k, v in azurerm_servicebus_queue.this : k => v.id }
}

output "queue_ids_zipmap" {
  description = "Map of namespace/queue composite key to a { name, id } object, for passing where both are needed together."
  value       = { for k, v in azurerm_servicebus_queue.this : k => { name = v.name, id = v.id } }
}

output "resource_group_name" {
  description = "Resource group name parsed from resource_group_id."
  value       = local.rg_name
}

output "subscription_id" {
  description = "Subscription id parsed from resource_group_id."
  value       = local.rg.subscription_id
}

output "subscription_ids" {
  description = "Map of namespace/topic/subscription composite key to subscription id."
  value       = { for k, v in azurerm_servicebus_subscription.this : k => v.id }
}

output "subscription_rule_ids" {
  description = "Map of namespace/topic/subscription/rule composite key to subscription rule id."
  value       = { for k, v in azurerm_servicebus_subscription_rule.this : k => v.id }
}

output "tags" {
  description = "The base tags applied to the namespaces."
  value       = var.tags
}

output "topic_authorization_rule_ids" {
  description = "Map of namespace/topic/rule composite key to topic authorization rule id."
  value       = { for k, v in azurerm_servicebus_topic_authorization_rule.this : k => v.id }
}

output "topic_ids" {
  description = "Map of namespace/topic composite key to topic id."
  value       = { for k, v in azurerm_servicebus_topic.this : k => v.id }
}

output "topic_ids_zipmap" {
  description = "Map of namespace/topic composite key to a { name, id } object, for passing where both are needed together."
  value       = { for k, v in azurerm_servicebus_topic.this : k => { name = v.name, id = v.id } }
}
