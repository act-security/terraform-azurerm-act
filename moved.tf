moved {
  from = azurerm_role_definition.scanner
  to   = azurerm_role_definition.act
}

moved {
  from = azurerm_role_assignment.scanner
  to   = azurerm_role_assignment.custom
}

moved {
  from = azurerm_resource_group.cloud_events
  to   = module.activity_logs[0].azurerm_resource_group.act
}

moved {
  from = azurerm_eventhub_namespace.cloud_events
  to   = module.activity_logs[0].azurerm_eventhub_namespace.act
}

moved {
  from = azurerm_eventhub.cloud_events["act-cloud-events-resource-logs"]
  to   = module.activity_logs[0].azurerm_eventhub.resource_logs
}

moved {
  from = azurerm_eventhub.cloud_events["act-cloud-events-activity-logs"]
  to   = module.activity_logs[0].azurerm_eventhub.activity_logs
}

moved {
  from = azurerm_eventhub.cloud_events["act-cloud-events-entra-logs"]
  to   = module.activity_logs[0].azurerm_eventhub.entra_logs
}

moved {
  from = azurerm_eventhub.cloud_events["act-cloud-events-vnet-flow-logs"]
  to   = module.activity_logs[0].azurerm_eventhub.vnet_flow_logs
}

moved {
  from = azurerm_role_assignment.cloud_events_receiver
  to   = module.activity_logs[0].azurerm_role_assignment.receiver
}

moved {
  from = azurerm_monitor_diagnostic_setting.activity_logs
  to   = module.activity_logs[0].azurerm_monitor_diagnostic_setting.activity_logs
}
