output "deployment_id" {
  description = "The deployment ID, passed through once every role exists."
  value       = var.deployment_id
  depends_on  = [azurerm_role_definition.act, azurerm_role_assignment.custom, azurerm_role_assignment.builtin]
}

output "azure_tenant_id" {
  description = "The Entra ID tenant the azurerm provider runs in."
  value       = data.azurerm_client_config.current.tenant_id
  depends_on  = [azurerm_role_definition.act, azurerm_role_assignment.custom, azurerm_role_assignment.builtin]
}

output "subscription_id" {
  description = "The connected subscription, null for a management group."
  value       = var.subscription_id
  depends_on  = [azurerm_role_definition.act, azurerm_role_assignment.custom, azurerm_role_assignment.builtin]
}

output "management_group_id" {
  description = "The connected management group, null for a subscription."
  value       = var.management_group_id
  depends_on  = [azurerm_role_definition.act, azurerm_role_assignment.custom, azurerm_role_assignment.builtin]
}

output "service_principal_id" {
  description = "Object ID of Act's service principal, the principal that holds the roles."
  value       = var.service_principal_id
  depends_on  = [azurerm_role_definition.act, azurerm_role_assignment.custom, azurerm_role_assignment.builtin]
}

output "scope" {
  description = "The ARM scope the roles are assigned at."
  value       = local.scope
  depends_on  = [azurerm_role_definition.act, azurerm_role_assignment.custom, azurerm_role_assignment.builtin]
}

output "custom_role_id" {
  description = "Resource ID of the custom role definition."
  value       = azurerm_role_definition.act.role_definition_resource_id
  depends_on  = [azurerm_role_assignment.custom, azurerm_role_assignment.builtin]
}

output "custom_role_name" {
  description = "Name of the custom role definition."
  value       = azurerm_role_definition.act.name
}

output "custom_role_actions" {
  description = "The actions the custom role holds."
  value       = local.custom_role_actions
}

output "role_assignment_ids" {
  description = "Role assignment IDs by role name: the custom role and each built-in role."
  value = merge(
    { (azurerm_role_definition.act.name) = azurerm_role_assignment.custom.id },
    { for id, assignment in azurerm_role_assignment.builtin : local.builtin_roles[id].name => assignment.id },
  )
}

output "ready" {
  description = "Always true, and depends on the custom role and every assignment. Reference it, or any other output, from the Act resource that registers this deployment: Terraform then creates that resource after the roles and destroys it before them."
  value       = true
  depends_on  = [azurerm_role_definition.act, azurerm_role_assignment.custom, azurerm_role_assignment.builtin, module.activity_logs]
}

output "deployment_version" {
  description = "The Act deployment version this release grants, stamped on the custom role's description as `[act:deployment-version=<version>]`."
  value       = local.deployment_version
}

output "permissions_hash" {
  description = "SHA-256 over the permission files of this release. Compare it across versions to see whether an upgrade changes what Act can read."
  value       = local.permissions_hash
}

output "event_hub_namespace_id" {
  description = "Resource ID of the Event Hub namespace the root module created with `logs_event_hub`, null without it. Pass it to `eventhub_namespace_id` of the `storage-account-logs` submodule."
  value       = one(module.activity_logs[*].namespace_id)
}

output "event_hub_names" {
  description = "The cloud-events hubs in the namespace, by log type, null without `logs_event_hub`."
  value       = one(module.activity_logs[*].eventhub_names)
}

output "activity_log_setting_ids" {
  description = "The activity log diagnostic setting on each subscription in scope, by subscription ID. Empty without `activity_logs`."
  value       = try(module.activity_logs[0].activity_log_setting_ids, {})
}

output "entra_admin_step" {
  description = "With entra_logs and logs_event_hub: what an Entra admin needs to create the tenant's Entra ID diagnostic setting that streams to Act's Event Hub. The root module never creates that setting; the `entra-logs` submodule does."
  value = local.entra_rule_id == null ? null : {
    namespace_id          = module.activity_logs[0].namespace_id
    event_hub_name        = local.entra_logs_hub
    authorization_rule_id = local.entra_rule_id
    log_categories        = local.entra_categories
    setting_name          = local.entra_setting
    rule_requirements     = "The rule needs Manage, Send and Listen rights (RootManageSharedAccessKey has all three). The Entra admin needs Microsoft.EventHub/namespaces/authorizationRules/listKeys/action on it, for example Contributor on the namespace, and the Security Administrator or Global Administrator role in Entra ID."
    portal_path           = "Microsoft Entra admin center > Monitoring and health > Diagnostic settings > Add diagnostic setting"
    az_rest_command = "az rest --method put --url 'https://management.azure.com/providers/microsoft.aadiam/diagnosticSettings/${local.entra_setting}?api-version=2017-04-01-preview' --body '${jsonencode({
      properties = {
        eventHubAuthorizationRuleId = local.entra_rule_id
        eventHubName                = local.entra_logs_hub
        logs                        = [for category in local.entra_categories : { category = category, enabled = true }]
      }
    })}'"
    terraform_snippet = join("\n", concat([
      "resource \"azurerm_monitor_aad_diagnostic_setting\" \"act\" {",
      "  name                           = \"${local.entra_setting}\"",
      "  eventhub_authorization_rule_id = \"${local.entra_rule_id}\"",
      "  eventhub_name                  = \"${local.entra_logs_hub}\"",
      ], flatten([for category in local.entra_categories : ["  enabled_log {", "    category = \"${category}\"", "  }"]]), ["}"]
    ))
  }
}
