variable "deployment_id" {
  type = string
}

variable "service_principal_id" {
  type = string
}

variable "resource_group_name" {
  type = string
}

locals {
  deployment12 = substr(replace(lower(var.deployment_id), "-", ""), 0, 12)
  tags         = { "act:purpose" = "cloud-events", "act:connection-id" = var.deployment_id }
}

resource "azurerm_resource_group" "act" {
  count = 1

  name     = var.resource_group_name
  location = "westus"
  tags     = local.tags
}

resource "azurerm_eventhub_namespace" "act" {
  name                = "act-events-westus-${local.deployment12}"
  location            = "westus"
  resource_group_name = azurerm_resource_group.act[0].name
  sku                 = "Standard"
  tags                = local.tags
}

resource "azurerm_eventhub" "resource_logs" {
  name              = "act-cloud-events-resource-logs"
  namespace_id      = azurerm_eventhub_namespace.act.id
  partition_count   = 32
  message_retention = 7
}

resource "azurerm_eventhub" "activity_logs" {
  name              = "act-cloud-events-activity-logs"
  namespace_id      = azurerm_eventhub_namespace.act.id
  partition_count   = 32
  message_retention = 7
}

resource "azurerm_eventhub" "entra_logs" {
  name              = "act-cloud-events-entra-logs"
  namespace_id      = azurerm_eventhub_namespace.act.id
  partition_count   = 32
  message_retention = 7
}

resource "azurerm_eventhub" "vnet_flow_logs" {
  name              = "act-cloud-events-vnet-flow-logs"
  namespace_id      = azurerm_eventhub_namespace.act.id
  partition_count   = 32
  message_retention = 7
}

resource "azurerm_eventhub_namespace_authorization_rule" "logs_writer" {
  name                = "act-logs-writer"
  namespace_name      = azurerm_eventhub_namespace.act.name
  resource_group_name = azurerm_resource_group.act[0].name
  send                = true
}

resource "azurerm_role_assignment" "receiver" {
  scope                = azurerm_eventhub_namespace.act.id
  role_definition_name = "Azure Event Hubs Data Receiver"
  principal_id         = var.service_principal_id
  principal_type       = "ServicePrincipal"
}

output "resource_group_id" {
  value = azurerm_resource_group.act[0].id
}

output "namespace_id" {
  value = azurerm_eventhub_namespace.act.id
}

output "hub_ids" {
  value = {
    resource_logs  = azurerm_eventhub.resource_logs.id
    activity_logs  = azurerm_eventhub.activity_logs.id
    entra_logs     = azurerm_eventhub.entra_logs.id
    vnet_flow_logs = azurerm_eventhub.vnet_flow_logs.id
  }
}

output "rule_id" {
  value = azurerm_eventhub_namespace_authorization_rule.logs_writer.id
}

output "receiver_id" {
  value = azurerm_role_assignment.receiver.id
}
