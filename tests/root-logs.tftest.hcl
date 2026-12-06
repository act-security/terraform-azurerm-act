mock_provider "azurerm" {
  mock_data "azurerm_client_config" {
    defaults = {
      subscription_id = "00000000-0000-0000-0000-000000000002"
    }
  }

  mock_data "azurerm_management_group" {
    defaults = {
      all_subscription_ids = ["00000000-0000-0000-0000-00000000000a", "00000000-0000-0000-0000-00000000000b"]
    }
  }
}

variables {
  deployment_id        = "5a7e2c1d-3b4f-4a6e-8c9d-0e1f2a3b4c5d"
  binding_marker       = "[act:binding=b1nd]"
  service_principal_id = "00000000-0000-0000-0000-000000000004"
  subscription_id      = "00000000-0000-0000-0000-000000000002"
  logs_event_hub = {
    subscription_id = "00000000-0000-0000-0000-000000000002"
    location        = "WestUS"
  }
}

run "activity_and_entra_logs_share_one_namespace" {
  command = plan

  variables {
    permission_groups = { activity_logs = {}, entra_logs = {} }
  }

  assert {
    condition     = length(module.activity_logs) == 1 && length(module.entra_logs) == 1
    error_message = "Both log types are wired."
  }

  assert {
    condition     = module.activity_logs[0].namespace_name == "act-events-westus-5a7e2c1d3b4f" && module.activity_logs[0].resource_group_name == "act-cloud-events-5a7e2c1d3b4f-rg"
    error_message = "The namespace is named as Act's deploy command names it, in the lowercased region."
  }

  assert {
    condition     = toset(keys(module.activity_logs[0].activity_log_setting_ids)) == toset(["00000000-0000-0000-0000-000000000002"])
    error_message = "A subscription scope streams its own activity log."
  }
}

run "entra_logs_alone_get_a_hub_and_no_activity_settings" {
  command = plan

  variables {
    permission_groups = { entra_logs = {} }
  }

  assert {
    condition     = length(module.activity_logs) == 1 && length(module.entra_logs) == 1 && length(module.activity_logs[0].activity_log_setting_ids) == 0
    error_message = "Entra ID logs alone create the namespace and hubs but no activity log setting."
  }
}

run "activity_logs_alone_skip_the_entra_setting" {
  command = plan

  variables {
    permission_groups = { activity_logs = {} }
  }

  assert {
    condition     = length(module.activity_logs) == 1 && length(module.entra_logs) == 0 && output.entra_diagnostic_setting_id == null
    error_message = "Activity logs alone create no Entra ID setting."
  }
}

run "management_group_covers_every_subscription" {
  command = plan

  variables {
    subscription_id     = null
    management_group_id = "contoso"
    permission_groups   = { activity_logs = {} }
  }

  assert {
    condition     = length(module.activity_logs[0].activity_log_setting_ids) == 2
    error_message = "Every subscription under the management group streams its activity log."
  }
}

run "no_logs_event_hub_keeps_v0_1_0_behaviour" {
  command = plan

  variables {
    logs_event_hub    = null
    permission_groups = { activity_logs = {}, entra_logs = {} }
  }

  assert {
    condition     = length(module.activity_logs) == 0 && length(module.entra_logs) == 0 && output.event_hub_namespace_id == null && length(output.activity_log_setting_ids) == 0
    error_message = "Without logs_event_hub the root module creates no log resources."
  }
}

run "logs_event_hub_without_log_groups_fails" {
  command = plan

  variables {
    permission_groups = { kubernetes = {} }
  }

  expect_failures = [azurerm_role_definition.act]
}

run "logs_event_hub_in_another_subscription_fails" {
  command = plan

  variables {
    permission_groups = { activity_logs = {} }
    logs_event_hub = {
      subscription_id = "00000000-0000-0000-0000-000000000009"
    }
  }

  expect_failures = [azurerm_role_definition.act]
}

run "logs_event_hub_rejects_unknown_keys" {
  command = plan

  variables {
    permission_groups = { activity_logs = {} }
    logs_event_hub = {
      subscription_id = "00000000-0000-0000-0000-000000000002"
      namespace_id    = "/subscriptions/00000000-0000-0000-0000-000000000002/resourceGroups/rg/providers/Microsoft.EventHub/namespaces/ns"
    }
  }

  expect_failures = [var.logs_event_hub]
}
