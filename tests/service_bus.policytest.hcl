policytest {
  targets = ["service_bus.policy.hcl"]
}

# What the module builds when only the required inputs are given. It leaves network_rule_set out.
resource "azurerm_servicebus_namespace" "module_defaults" {
  attrs = {
    local_auth_enabled            = false
    public_network_access_enabled = true
    network_rule_set              = []
  }
}

# What Azure fills in when network_rule_set is left out. There are no rules to enforce.
resource "azurerm_servicebus_namespace" "allow_without_rules" {
  attrs = {
    local_auth_enabled            = false
    public_network_access_enabled = true
    network_rule_set              = [{ default_action = "Allow", ip_rules = [], network_rules = [] }]
  }
}

resource "azurerm_servicebus_namespace" "listed_addresses_only" {
  attrs = {
    local_auth_enabled            = false
    public_network_access_enabled = true
    network_rule_set              = [{ default_action = "Deny", ip_rules = ["203.0.113.0/24"], network_rules = [] }]
  }
}

resource "azurerm_servicebus_namespace" "listed_subnets_only" {
  attrs = {
    local_auth_enabled            = false
    public_network_access_enabled = true
    network_rule_set              = [{ default_action = "Deny", ip_rules = null, network_rules = [{ subnet_id = "example" }] }]
  }
}

# With public access off, only private endpoints work and the rules do not matter.
resource "azurerm_servicebus_namespace" "public_access_off" {
  attrs = {
    local_auth_enabled            = false
    public_network_access_enabled = false
    network_rule_set              = [{ default_action = "Allow", ip_rules = ["203.0.113.0/24"], network_rules = [] }]
  }
}

resource "azurerm_servicebus_namespace" "sas_keys_on" {
  expect_failure = true
  attrs = {
    local_auth_enabled            = true
    public_network_access_enabled = true
    network_rule_set              = []
  }
}

resource "azurerm_servicebus_namespace" "ip_rules_not_enforced" {
  expect_failure = true
  attrs = {
    local_auth_enabled            = false
    public_network_access_enabled = true
    network_rule_set              = [{ default_action = "Allow", ip_rules = ["203.0.113.0/24"], network_rules = [] }]
  }
}

resource "azurerm_servicebus_namespace" "subnet_rules_not_enforced" {
  expect_failure = true
  attrs = {
    local_auth_enabled            = false
    public_network_access_enabled = true
    network_rule_set              = [{ default_action = "Allow", ip_rules = null, network_rules = [{ subnet_id = "example" }] }]
  }
}

# What the module builds for a queue with only a name.
resource "azurerm_servicebus_queue" "module_defaults" {
  attrs = {
    dead_lettering_on_message_expiration = true
  }
}

resource "azurerm_servicebus_queue" "expired_messages_dropped" {
  expect_failure = true
  attrs = {
    dead_lettering_on_message_expiration = false
  }
}

# What the module builds for a subscription with only a name.
resource "azurerm_servicebus_subscription" "module_defaults" {
  attrs = {
    dead_lettering_on_message_expiration = true
  }
}

resource "azurerm_servicebus_subscription" "expired_messages_dropped" {
  expect_failure = true
  attrs = {
    dead_lettering_on_message_expiration = false
  }
}

# A subscription has no provider default for it, and Azure then drops expired messages.
resource "azurerm_servicebus_subscription" "dead_lettering_left_out" {
  expect_failure = true
  attrs = {
    dead_lettering_on_message_expiration = null
  }
}
