variable "deployment_id" {
  type = string
}

variable "subscription_id" {
  type = string
}

variable "service_principal_id" {
  type = string
}

locals {
  deployment12 = substr(replace(lower(var.deployment_id), "-", ""), 0, 12)
  scope        = "/subscriptions/${var.subscription_id}"
  tags         = { "act:purpose" = "cloud-events", "act:connection-id" = var.deployment_id }
  hubs         = ["act-cloud-events-resource-logs", "act-cloud-events-activity-logs", "act-cloud-events-entra-logs", "act-cloud-events-vnet-flow-logs"]
}

resource "azurerm_role_definition" "scanner" {
  name              = "ActScannerRole-${var.deployment_id}"
  scope             = local.scope
  description       = "Custom role for Act Security to scan Azure resources"
  assignable_scopes = [local.scope]

  permissions {
    actions = ["*/read"]
  }
}

resource "azurerm_role_assignment" "scanner" {
  scope                            = local.scope
  role_definition_id               = azurerm_role_definition.scanner.role_definition_resource_id
  principal_id                     = var.service_principal_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
}

resource "azurerm_role_assignment" "builtin" {
  for_each = toset(["7f6c6a51-bcf8-42ba-9220-52d62157d7db"])

  scope                            = local.scope
  role_definition_id               = "${local.scope}/providers/Microsoft.Authorization/roleDefinitions/${each.key}"
  principal_id                     = var.service_principal_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
}

resource "azurerm_resource_group" "cloud_events" {
  count = 1

  name     = "act-cloud-events-${local.deployment12}-rg"
  location = "westus"
  tags     = local.tags
}

resource "azurerm_eventhub_namespace" "cloud_events" {
  count = 1

  name                = "act-events-westus-${local.deployment12}"
  location            = "westus"
  resource_group_name = azurerm_resource_group.cloud_events[0].name
  sku                 = "Standard"
  tags                = local.tags
}

resource "azurerm_eventhub" "cloud_events" {
  for_each = toset(local.hubs)

  name              = each.key
  namespace_id      = azurerm_eventhub_namespace.cloud_events[0].id
  partition_count   = 32
  message_retention = 7
}

resource "azurerm_role_assignment" "cloud_events_receiver" {
  count = 1

  scope                            = azurerm_eventhub_namespace.cloud_events[0].id
  role_definition_name             = "Azure Event Hubs Data Receiver"
  principal_id                     = var.service_principal_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
}

resource "azurerm_monitor_diagnostic_setting" "activity_logs" {
  for_each = toset([var.subscription_id])

  name                           = "act-cloud-events-${local.deployment12}"
  target_resource_id             = "/subscriptions/${each.key}"
  eventhub_authorization_rule_id = "${azurerm_eventhub_namespace.cloud_events[0].id}/authorizationRules/RootManageSharedAccessKey"
  eventhub_name                  = "act-cloud-events-activity-logs"

  enabled_log {
    category = "Administrative"
  }
}

output "role_definition_id" {
  value = azurerm_role_definition.scanner.id
}

output "custom_assignment_id" {
  value = azurerm_role_assignment.scanner.id
}

output "builtin_assignment_ids" {
  value = { for role_id, assignment in azurerm_role_assignment.builtin : role_id => assignment.id }
}

output "namespace_id" {
  value = azurerm_eventhub_namespace.cloud_events[0].id
}

output "activity_log_setting_ids" {
  value = { for subscription_id, setting in azurerm_monitor_diagnostic_setting.activity_logs : subscription_id => setting.id }
}
