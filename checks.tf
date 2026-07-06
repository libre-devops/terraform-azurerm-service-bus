# Post-plan sanity checks: informational (warn), they never fail an apply.

check "has_namespaces" {
  assert {
    condition     = length(var.namespaces) > 0
    error_message = "No namespaces are defined: the module call creates nothing."
  }
}

# SAS credentials are the legacy posture; Entra ID data-plane roles are the default here. Legal,
# sometimes necessary (older SDKs, AMQP clients without token support), always worth seeing.
check "local_auth_is_visible" {
  assert {
    condition     = alltrue([for n in values(var.namespaces) : !n.local_auth_enabled])
    error_message = "At least one namespace enables local (SAS) authentication: prefer Entra ID data-plane roles where the clients allow it."
  }
}

# A subscription without rules receives everything its topic gets; a subscription whose
# dead-letter forwarding loops to its own topic is a classic footgun. Keep the simple one
# visible: topics with subscriptions but no filter rules anywhere are often intentional
# (fan-out), sometimes a missed filter.
check "unfiltered_subscriptions_are_visible" {
  assert {
    condition = alltrue(flatten([
      for n in values(var.namespaces) : [
        for t in values(n.topics) : [
          for s in values(t.subscriptions) : length(s.rules) > 0
        ]
      ]
    ]))
    error_message = "At least one topic subscription has no filter rules: it receives every message on the topic (fine for fan-out, worth confirming)."
  }
}
