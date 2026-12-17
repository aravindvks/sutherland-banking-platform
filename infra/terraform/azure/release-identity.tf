# SBP Deployment Services' release workflow: a managed identity that GitHub Actions in the bank's environments
# repository signs in as with OIDC (no stored keys) to push images and the packaged hub chart to this ACR.
# Off until release_github_repository is set. Push only: no Key Vault, cluster or Terraform rights.

variable "release_github_repository" {
  description = "The bank's environments repository (owner/name) whose release workflow pushes to ACR. Empty: no release identity."
  type        = string
  default     = ""
  validation {
    condition     = can(regex("^$|^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", var.release_github_repository))
    error_message = "release_github_repository must be owner/name, or empty."
  }
}

variable "release_github_ref" {
  description = "The only branch whose workflows may push."
  type        = string
  default     = "refs/heads/main"
}

resource "azurerm_user_assigned_identity" "release" {
  count               = var.release_github_repository != "" ? 1 : 0
  name                = "${local.name}-sbp-release"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
}

resource "azurerm_federated_identity_credential" "release" {
  count               = var.release_github_repository != "" ? 1 : 0
  name                = "github-release"
  resource_group_name = azurerm_resource_group.rg.name
  parent_id           = azurerm_user_assigned_identity.release[0].id
  audience            = ["api://AzureADTokenExchange"]
  issuer              = "https://token.actions.githubusercontent.com"
  subject             = "repo:${var.release_github_repository}:ref:${var.release_github_ref}"
}

resource "azurerm_role_assignment" "release_acr" {
  count                = var.release_github_repository != "" ? 1 : 0
  scope                = azurerm_container_registry.acr.id
  role_definition_name = "AcrPush"
  principal_id         = azurerm_user_assigned_identity.release[0].principal_id
}

output "release_client_id" {
  description = "env.yaml ci.azureClientId: the identity SBP-DS's release workflow signs in as to push to ACR."
  value       = try(azurerm_user_assigned_identity.release[0].client_id, null)
}

output "subscription_id" {
  description = "env.yaml ci.azureSubscriptionId."
  value       = var.subscription_id
}
