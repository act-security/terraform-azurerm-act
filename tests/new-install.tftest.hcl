mock_provider "azurerm" {
  mock_data "azurerm_client_config" {
    defaults = {
      subscription_id = "00000000-0000-0000-0000-000000000002"
    }
  }

  mock_data "azurerm_eventhub_namespace" {
    defaults = {
      name                = "existing"
      resource_group_name = "rg"
      tags = {
        "act:purpose"       = "cloud-events"
        "act:connection-id" = "5a7e2c1d-3b4f-4a6e-8c9d-0e1f2a3b4c5d"
      }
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
}

run "subscription_with_kubernetes_and_activity_logs_creates_a_namespace" {
  command = plan

  variables {
    subscription_id   = "00000000-0000-0000-0000-000000000002"
    permission_groups = { access_map = {}, kubernetes = {}, activity_logs = {} }
    logs_event_hub = {
      subscription_id = "00000000-0000-0000-0000-000000000002"
      location        = "westus"
    }
  }

  assert {
    condition     = length(azurerm_role_assignment.builtin) == 1 && length(module.activity_logs) == 1 && length(module.activity_logs[0].eventhub_names) == 4
    error_message = "One built-in role, plus a new namespace with its four hubs."
  }

  assert {
    condition     = toset(keys(module.activity_logs[0].activity_log_setting_ids)) == toset(["00000000-0000-0000-0000-000000000002"]) && output.entra_admin_step == null
    error_message = "The subscription streams its activity log and Entra ID logs stay off."
  }
}

run "management_group_with_activity_and_entra_logs" {
  command = plan

  variables {
    management_group_id = "contoso"
    permission_groups   = { access_map = {}, activity_logs = {}, entra_logs = {} }
    logs_event_hub = {
      subscription_id = "00000000-0000-0000-0000-000000000002"
      location        = "westus"
    }
  }

  assert {
    condition     = azurerm_role_definition.act.scope == "/providers/Microsoft.Management/managementGroups/contoso" && length(module.activity_logs[0].activity_log_setting_ids) == 2
    error_message = "Every subscription under the management group streams its activity log."
  }

  assert {
    condition     = output.entra_admin_step.event_hub_name == "act-cloud-events-entra-logs"
    error_message = "Entra ID logs get their admin step."
  }
}

run "logs_event_hub_with_an_existing_namespace" {
  command = plan

  variables {
    subscription_id   = "00000000-0000-0000-0000-000000000002"
    permission_groups = { access_map = {}, activity_logs = {} }
    logs_event_hub = {
      subscription_id = "00000000-0000-0000-0000-000000000002"
      namespace_id    = "/subscriptions/00000000-0000-0000-0000-000000000002/resourceGroups/rg/providers/Microsoft.EventHub/namespaces/existing"
    }
  }

  assert {
    condition     = length(module.activity_logs[0].eventhub_names) == 0 && output.event_hub_namespace_id == "/subscriptions/00000000-0000-0000-0000-000000000002/resourceGroups/rg/providers/Microsoft.EventHub/namespaces/existing"
    error_message = "The existing namespace is reused and nothing is created in it."
  }
}

run "access_map_only" {
  command = plan

  variables {
    subscription_id   = "00000000-0000-0000-0000-000000000002"
    permission_groups = { access_map = {} }
  }

  assert {
    condition     = length(azurerm_role_assignment.builtin) == 0 && length(module.activity_logs) == 0 && output.event_hub_namespace_id == null
    error_message = "access_map alone assigns the custom role and creates no log resources."
  }
}
