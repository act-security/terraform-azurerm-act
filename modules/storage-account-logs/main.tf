data "azurerm_client_config" "current" {}

locals {
  account_id_parts        = split("/", var.storage_account_id)
  account_subscription_id = lower(local.account_id_parts[2])
  account_resource_group  = local.account_id_parts[4]
  account_name            = local.account_id_parts[8]

  eventhub_name    = "act-cloud-events-resource-logs"
  setting_name     = "act-cloud-events"
  writer_rule_name = "act-logs-writer"
  writer_rule_id   = data.azurerm_eventhub_namespace_authorization_rule.writer.id

  namespace_id_parts        = split("/", var.eventhub_namespace_id)
  namespace_subscription_id = lower(local.namespace_id_parts[2])
  namespace_resource_group  = local.namespace_id_parts[4]
  namespace_name            = local.namespace_id_parts[8]
  create_rule_command       = "az eventhubs namespace authorization-rule create --name ${local.writer_rule_name} --rights Send --namespace-name ${local.namespace_name} --resource-group ${local.namespace_resource_group} --subscription ${local.namespace_subscription_id}"

  account_kind = data.azurerm_storage_account.target.account_kind
  services = (
    contains(["BlobStorage", "BlockBlobStorage"], local.account_kind) ? ["blob"]
    : local.account_kind == "FileStorage" ? ["file"]
    : ["blob", "file", "queue", "table"]
  )
  targets = merge(
    { account = var.storage_account_id },
    { for service in local.services : service => "${var.storage_account_id}/${service}Services/default" },
  )
}

data "azurerm_storage_account" "target" {
  name                = local.account_name
  resource_group_name = local.account_resource_group

  lifecycle {
    precondition {
      condition     = lower(data.azurerm_client_config.current.subscription_id) == local.account_subscription_id
      error_message = "Configure the azurerm provider for subscription ${local.account_subscription_id}, the storage account's subscription."
    }
  }
}

data "azurerm_eventhub_namespace_authorization_rule" "writer" {
  name                = local.writer_rule_name
  namespace_name      = local.namespace_name
  resource_group_name = local.namespace_resource_group

  lifecycle {
    precondition {
      condition     = local.namespace_subscription_id == lower(data.azurerm_client_config.current.subscription_id)
      error_message = "Configure the azurerm provider for subscription ${local.namespace_subscription_id}, the Event Hub namespace's subscription."
    }

    postcondition {
      condition     = self.send
      error_message = "The ${local.namespace_name} namespace's ${local.writer_rule_name} rule lacks the Send right. Fix it with: ${local.create_rule_command}"
    }
  }
}

data "azurerm_monitor_diagnostic_categories" "target" {
  for_each = local.targets

  resource_id = each.value
}

resource "azurerm_monitor_diagnostic_setting" "service" {
  for_each = toset(local.services)

  name                           = local.setting_name
  target_resource_id             = local.targets[each.value]
  eventhub_name                  = local.eventhub_name
  eventhub_authorization_rule_id = local.writer_rule_id

  enabled_log {
    category_group = "allLogs"
  }

  dynamic "enabled_metric" {
    for_each = var.send_metrics ? data.azurerm_monitor_diagnostic_categories.target[each.value].metrics : []
    content {
      category = enabled_metric.value
    }
  }
}

resource "azurerm_monitor_diagnostic_setting" "account" {
  count = var.send_metrics ? 1 : 0

  name                           = local.setting_name
  target_resource_id             = var.storage_account_id
  eventhub_name                  = local.eventhub_name
  eventhub_authorization_rule_id = local.writer_rule_id

  dynamic "enabled_metric" {
    for_each = data.azurerm_monitor_diagnostic_categories.target["account"].metrics
    content {
      category = enabled_metric.value
    }
  }
}
