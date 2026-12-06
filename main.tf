data "azurerm_client_config" "current" {}

locals {
  permissions_dir = "${path.module}/permissions"
  manifest        = jsondecode(file("${local.permissions_dir}/manifest.json"))
  builtin_roles   = { for role in jsondecode(file("${local.permissions_dir}/${local.manifest.builtin_roles_file}")) : role.id => role }
  core_actions    = jsondecode(file("${local.permissions_dir}/${local.manifest.custom_role.actions_file}"))
  groups          = { for entry in local.manifest.permission_groups : entry.group => entry }

  scope_inputs = [for value in [var.subscription_id, var.management_group_id] : value if value != null]
  scope = (
    var.subscription_id != null ? "/subscriptions/${var.subscription_id}"
    : var.management_group_id != null ? "/providers/Microsoft.Management/managementGroups/${var.management_group_id}"
    : ""
  )
  builtin_role_definition_scope = var.subscription_id != null ? local.scope : ""

  group_mode       = var.permission_groups != null
  requested_groups = local.group_mode ? keys(var.permission_groups) : []
  activity_logs_on = contains(local.requested_groups, "activity_logs")
  entra_logs_on    = contains(local.requested_groups, "entra_logs")
  log_groups_on    = local.activity_logs_on || local.entra_logs_on
  logs_on          = local.log_groups_on && var.logs_event_hub != null
  entra_logs_hub   = "act-cloud-events-entra-logs"
  entra_setting    = "act-cloud-events-${substr(replace(lower(var.deployment_id), "-", ""), 0, 12)}"
  entra_categories = ["AuditLogs", "SignInLogs", "NonInteractiveUserSignInLogs", "ServicePrincipalSignInLogs", "ManagedIdentitySignInLogs"]
  entra_rule_id    = local.logs_on && local.entra_logs_on ? "${module.activity_logs[0].namespace_id}/authorizationRules/RootManageSharedAccessKey" : null
  unknown_groups   = [for group in local.requested_groups : group if !contains(keys(local.groups), group)]
  role_groups      = local.group_mode ? [for group in distinct(concat(["access_map"], local.requested_groups)) : group if contains(keys(local.groups), group)] : []

  group_actions = flatten([
    for group in local.role_groups : jsondecode(file("${local.permissions_dir}/${local.groups[group].actions_file}")) if try(local.groups[group].actions_file, null) != null
  ])
  custom_role_actions = distinct(concat(local.core_actions, local.group_actions))

  legacy_builtin_role_ids = keys(local.builtin_roles)
  group_builtin_role_ids  = flatten([for group in local.role_groups : local.groups[group].builtin_role_ids])
  group_mode_builtin_role_ids = distinct(concat(
    var.keep_legacy_builtin_roles ? local.legacy_builtin_role_ids : [],
    local.group_builtin_role_ids,
  ))
  builtin_role_ids = var.assign_builtin_roles ? (local.group_mode ? local.group_mode_builtin_role_ids : local.legacy_builtin_role_ids) : []

  custom_role_name   = coalesce(var.custom_role_name, "${local.manifest.custom_role.name_prefix}-${var.deployment_id}")
  deployment_version = local.manifest.deployment_version

  permission_files = concat(
    ["manifest.json", local.manifest.builtin_roles_file, local.manifest.graph_app_roles_file, local.manifest.custom_role.actions_file],
    [for entry in local.manifest.permission_groups : entry.actions_file if try(entry.actions_file, null) != null],
  )
  permissions_hash = sha256(join("", [for name in local.permission_files : filesha256("${local.permissions_dir}/${name}")]))
}

resource "azurerm_role_definition" "act" {
  name              = local.custom_role_name
  scope             = local.scope
  description       = "${local.manifest.custom_role.description} ${var.binding_marker} [act:deployment-version=${local.deployment_version}]"
  assignable_scopes = [local.scope]

  permissions {
    actions = local.custom_role_actions
  }

  lifecycle {
    precondition {
      condition     = length(local.scope_inputs) == 1
      error_message = "Set exactly one of subscription_id and management_group_id."
    }

    precondition {
      condition     = var.logs_event_hub == null || local.log_groups_on
      error_message = "logs_event_hub is allowed only with activity_logs or entra_logs in permission_groups."
    }

    precondition {
      condition     = var.logs_event_hub == null || try(var.logs_event_hub.namespace_id, null) != null || lower(data.azurerm_client_config.current.subscription_id) == lower(try(var.logs_event_hub.subscription_id, ""))
      error_message = "logs_event_hub.subscription_id must be the subscription the azurerm provider is configured for."
    }

    precondition {
      condition     = length(local.unknown_groups) == 0
      error_message = "permission_groups has unknown groups: ${join(", ", local.unknown_groups)}. Valid groups: ${join(", ", keys(local.groups))}."
    }
  }
}

resource "azurerm_role_assignment" "custom" {
  scope                            = azurerm_role_definition.act.scope
  role_definition_id               = azurerm_role_definition.act.role_definition_resource_id
  principal_id                     = var.service_principal_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
}

resource "azurerm_role_assignment" "builtin" {
  for_each = toset(local.builtin_role_ids)

  scope                            = azurerm_role_definition.act.scope
  role_definition_id               = "${local.builtin_role_definition_scope}/providers/Microsoft.Authorization/roleDefinitions/${each.key}"
  principal_id                     = var.service_principal_id
  principal_type                   = "ServicePrincipal"
  skip_service_principal_aad_check = true
}

module "activity_logs" {
  source = "./modules/activity-logs"
  count  = local.logs_on ? 1 : 0

  deployment_id         = var.deployment_id
  service_principal_id  = var.service_principal_id
  location              = lower(coalesce(try(var.logs_event_hub.location, null), "westus"))
  subscription_ids      = local.activity_logs_on && var.subscription_id != null ? [var.subscription_id] : []
  management_group_id   = local.activity_logs_on ? var.management_group_id : null
  existing_namespace_id = try(var.logs_event_hub.namespace_id, null)
  lock_namespace        = false
}
