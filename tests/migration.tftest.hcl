mock_provider "azurerm" {
  mock_data "azurerm_client_config" {
    defaults = {
      subscription_id = "00000000-0000-0000-0000-000000000002"
    }
  }

  mock_resource "azurerm_resource_group" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000002/resourceGroups/mock-rg"
    }
  }

  mock_resource "azurerm_eventhub_namespace" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000002/resourceGroups/mock-rg/providers/Microsoft.EventHub/namespaces/mock-ns"
    }
  }

  mock_resource "azurerm_role_definition" {
    defaults = {
      role_definition_resource_id = "/subscriptions/00000000-0000-0000-0000-000000000002/providers/Microsoft.Authorization/roleDefinitions/12345678-1234-1234-1234-123456789012"
    }
  }
}

run "legacy_connector_state" {
  command   = apply
  state_key = "legacy-connector"

  module {
    source = "./tests/fixtures/legacy-connector"
  }

  variables {
    deployment_id        = "5a7e2c1d-3b4f-4a6e-8c9d-0e1f2a3b4c5d"
    subscription_id      = "00000000-0000-0000-0000-000000000002"
    service_principal_id = "00000000-0000-0000-0000-000000000004"
  }
}

run "adopts_the_legacy_connector_state_without_replacing_anything" {
  command   = plan
  state_key = "legacy-connector"

  variables {
    deployment_id        = "5a7e2c1d-3b4f-4a6e-8c9d-0e1f2a3b4c5d"
    binding_marker       = "[act:binding=b1nd]"
    service_principal_id = "00000000-0000-0000-0000-000000000004"
    subscription_id      = "00000000-0000-0000-0000-000000000002"
    permission_groups    = { access_map = {}, kubernetes = {}, activity_logs = {} }
    logs_event_hub = {
      subscription_id = "00000000-0000-0000-0000-000000000002"
      location        = "westus"
    }
  }

  assert {
    condition     = azurerm_role_definition.act.id == run.legacy_connector_state.role_definition_id
    error_message = "The custom role keeps its state."
  }

  assert {
    condition     = azurerm_role_assignment.custom.id == run.legacy_connector_state.custom_assignment_id
    error_message = "The custom role assignment keeps its state."
  }

  assert {
    condition     = azurerm_role_assignment.builtin["7f6c6a51-bcf8-42ba-9220-52d62157d7db"].id == run.legacy_connector_state.builtin_assignment_ids["7f6c6a51-bcf8-42ba-9220-52d62157d7db"]
    error_message = "The built-in role assignment keeps its state."
  }

  assert {
    condition     = module.activity_logs[0].root_manage_rule_id == "${run.legacy_connector_state.namespace_id}/authorizationRules/RootManageSharedAccessKey"
    error_message = "The namespace keeps its state."
  }

  assert {
    condition     = module.activity_logs[0].activity_log_setting_ids == run.legacy_connector_state.activity_log_setting_ids
    error_message = "The activity log diagnostic settings keep their state."
  }
}

run "legacy_eventhub_state" {
  command   = apply
  state_key = "legacy-eventhub"

  module {
    source = "./tests/fixtures/legacy-eventhub"
  }

  variables {
    deployment_id        = "5a7e2c1d-3b4f-4a6e-8c9d-0e1f2a3b4c5d"
    service_principal_id = "00000000-0000-0000-0000-000000000004"
    resource_group_name  = "act-cloud-events-westus-rg"
  }
}

run "adopts_the_legacy_eventhub_state_without_replacing_anything" {
  command   = plan
  state_key = "legacy-eventhub"

  module {
    source = "./modules/activity-logs"
  }

  variables {
    deployment_id        = "5a7e2c1d-3b4f-4a6e-8c9d-0e1f2a3b4c5d"
    service_principal_id = "00000000-0000-0000-0000-000000000004"
    location             = "westus"
    resource_group_name  = "act-cloud-events-westus-rg"
  }

  assert {
    condition     = azurerm_resource_group.act[0].id == run.legacy_eventhub_state.resource_group_id
    error_message = "The resource group keeps its state."
  }

  assert {
    condition     = azurerm_eventhub_namespace.act[0].id == run.legacy_eventhub_state.namespace_id
    error_message = "The namespace keeps its state."
  }

  assert {
    condition = (
      azurerm_eventhub.act["resource_logs"].id == run.legacy_eventhub_state.hub_ids.resource_logs
      && azurerm_eventhub.act["activity_logs"].id == run.legacy_eventhub_state.hub_ids.activity_logs
      && azurerm_eventhub.act["entra_logs"].id == run.legacy_eventhub_state.hub_ids.entra_logs
      && azurerm_eventhub.act["vnet_flow_logs"].id == run.legacy_eventhub_state.hub_ids.vnet_flow_logs
    )
    error_message = "The four hubs keep their state under their log type keys."
  }

  assert {
    condition     = azurerm_eventhub_namespace_authorization_rule.logs_writer[0].id == run.legacy_eventhub_state.rule_id
    error_message = "The logs writer rule keeps its state."
  }

  assert {
    condition     = azurerm_role_assignment.receiver[0].id == run.legacy_eventhub_state.receiver_id
    error_message = "The receiver role assignment keeps its state."
  }
}
