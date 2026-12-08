locals {
  deployment12        = substr(replace(lower(var.deployment_id), "-", ""), 0, 12)
  new_namespace_name  = coalesce(var.namespace_name, "act-events-${var.location}-${local.deployment12}")
  resource_group_name = coalesce(var.resource_group_name, "act-cloud-events-${local.deployment12}-rg")
  setting_name        = "act-cloud-events-${local.deployment12}"

  cloud_events_hubs = {
    resource_logs  = "act-cloud-events-resource-logs"
    activity_logs  = "act-cloud-events-activity-logs"
    entra_logs     = "act-cloud-events-entra-logs"
    vnet_flow_logs = "act-cloud-events-vnet-flow-logs"
  }
  partition_count        = 32
  message_retention_days = 7
  maximum_throughput     = 20

  activity_log_categories = ["Administrative", "Security", "ServiceHealth", "Alert", "Recommendation", "Policy", "Autoscale", "ResourceHealth"]
  subscription_ids = toset(concat(
    [for id in var.subscription_ids : lower(id)],
    [for id in try(data.azurerm_management_group.scope[0].all_subscription_ids, []) : lower(id)],
  ))

  tags = merge(var.tags, {
    "act:purpose"       = "cloud-events"
    "act:connection-id" = lower(var.deployment_id)
  })

  create_namespace    = var.existing_namespace_id == null
  namespace_id        = local.create_namespace ? azurerm_eventhub_namespace.act[0].id : var.existing_namespace_id
  namespace_name      = local.create_namespace ? azurerm_eventhub_namespace.act[0].name : split("/", var.existing_namespace_id)[8]
  namespace_group     = local.create_namespace ? azurerm_eventhub_namespace.act[0].resource_group_name : split("/", var.existing_namespace_id)[4]
  root_manage_rule_id = "${local.namespace_id}/authorizationRules/RootManageSharedAccessKey"
}

resource "azurerm_resource_group" "act" {
  count = local.create_namespace && var.create_resource_group ? 1 : 0

  name     = local.resource_group_name
  location = var.location
  tags     = local.tags
}

data "azurerm_resource_group" "existing" {
  count = local.create_namespace && !var.create_resource_group ? 1 : 0

  name = local.resource_group_name
}

resource "azurerm_eventhub_namespace" "act" {
  count = local.create_namespace ? 1 : 0

  name                     = local.new_namespace_name
  resource_group_name      = var.create_resource_group ? azurerm_resource_group.act[0].name : data.azurerm_resource_group.existing[0].name
  location                 = var.location
  sku                      = "Standard"
  capacity                 = 1
  auto_inflate_enabled     = true
  maximum_throughput_units = local.maximum_throughput
  minimum_tls_version      = "1.2"
  tags                     = local.tags
}

resource "azurerm_eventhub" "act" {
  for_each = local.create_namespace ? local.cloud_events_hubs : {}

  name              = each.value
  namespace_id      = local.namespace_id
  partition_count   = local.partition_count
  message_retention = local.message_retention_days
}

resource "azurerm_eventhub_namespace_authorization_rule" "logs_writer" {
  count = local.create_namespace ? 1 : 0

  name                = "act-logs-writer"
  namespace_name      = local.namespace_name
  resource_group_name = local.namespace_group
  send                = true
  listen              = false
  manage              = false
}

resource "azurerm_role_assignment" "receiver" {
  count = local.create_namespace ? 1 : 0

  scope                            = local.namespace_id
  role_definition_name             = "Azure Event Hubs Data Receiver"
  principal_id                     = var.service_principal_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true

  lifecycle {
    ignore_changes = [skip_service_principal_aad_check]
  }
}

resource "azurerm_management_lock" "namespace" {
  count = local.create_namespace && var.lock_namespace ? 1 : 0

  name       = "act-cloud-events"
  scope      = local.namespace_id
  lock_level = "CanNotDelete"
  notes      = "Act reads cloud events from this namespace."

  depends_on = [azurerm_eventhub.act, azurerm_eventhub_namespace_authorization_rule.logs_writer, azurerm_role_assignment.receiver]
}

data "azurerm_eventhub_namespace" "existing" {
  count = local.create_namespace ? 0 : 1

  name                = local.namespace_name
  resource_group_name = local.namespace_group

  lifecycle {
    postcondition {
      condition     = lower(try(self.tags["act:purpose"], "")) == "cloud-events"
      error_message = "existing_namespace_id is not a cloud-events namespace: its act:purpose tag must be cloud-events."
    }
    postcondition {
      condition     = lower(try(self.tags["act:connection-id"], "")) == lower(var.deployment_id)
      error_message = "existing_namespace_id belongs to another deployment: its act:connection-id tag must be this deployment_id."
    }
  }
}

data "azurerm_eventhub" "existing_activity_logs" {
  count = local.create_namespace ? 0 : 1

  name                = local.cloud_events_hubs.activity_logs
  namespace_name      = data.azurerm_eventhub_namespace.existing[0].name
  resource_group_name = data.azurerm_eventhub_namespace.existing[0].resource_group_name
}

data "azurerm_management_group" "scope" {
  count = var.management_group_id == null ? 0 : 1

  name = var.management_group_id
}

resource "azurerm_monitor_diagnostic_setting" "activity_logs" {
  for_each = local.subscription_ids

  name                           = local.setting_name
  target_resource_id             = "/subscriptions/${each.key}"
  eventhub_authorization_rule_id = local.root_manage_rule_id
  eventhub_name                  = local.cloud_events_hubs.activity_logs

  dynamic "enabled_log" {
    for_each = local.activity_log_categories
    content {
      category = enabled_log.value
    }
  }

  lifecycle {
    ignore_changes = [storage_account_id, log_analytics_workspace_id, log_analytics_destination_type, partner_solution_id]
  }

  depends_on = [azurerm_eventhub.act, azurerm_role_assignment.receiver, data.azurerm_eventhub.existing_activity_logs]
}

moved {
  from = azurerm_eventhub_namespace.act
  to   = azurerm_eventhub_namespace.act[0]
}

moved {
  from = azurerm_eventhub_namespace_authorization_rule.logs_writer
  to   = azurerm_eventhub_namespace_authorization_rule.logs_writer[0]
}

moved {
  from = azurerm_role_assignment.receiver
  to   = azurerm_role_assignment.receiver[0]
}

moved {
  from = azurerm_eventhub.resource_logs
  to   = azurerm_eventhub.act["resource_logs"]
}

moved {
  from = azurerm_eventhub.activity_logs
  to   = azurerm_eventhub.act["activity_logs"]
}

moved {
  from = azurerm_eventhub.entra_logs
  to   = azurerm_eventhub.act["entra_logs"]
}

moved {
  from = azurerm_eventhub.vnet_flow_logs
  to   = azurerm_eventhub.act["vnet_flow_logs"]
}
