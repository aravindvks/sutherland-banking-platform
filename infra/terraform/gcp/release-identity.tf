# SBP Deployment Services' release workflow: a service account that GitHub Actions in the bank's environments
# repository impersonates through Workload Identity Federation (no keys) to push images and the packaged hub chart
# to Artifact Registry. Off until release_github_repository is set. Push only: no secrets, cluster or Terraform rights.

variable "release_github_repository" {
  description = "The bank's environments repository (owner/name) whose release workflow pushes to Artifact Registry. Empty: none."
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

locals {
  release = var.release_github_repository != ""
}

# Pool IDs stay reserved for 30 days after deletion, hence the suffix.
resource "google_iam_workload_identity_pool" "github" {
  count                     = local.release ? 1 : 0
  workload_identity_pool_id = "${local.name}-gh-${local.suffix}"
  display_name              = "${local.name} GitHub Actions"
  depends_on                = [google_project_service.api]
}

resource "google_iam_workload_identity_pool_provider" "github" {
  count                              = local.release ? 1 : 0
  workload_identity_pool_id          = google_iam_workload_identity_pool.github[0].workload_identity_pool_id
  workload_identity_pool_provider_id = "github"
  display_name                       = "GitHub Actions"
  attribute_mapping = {
    "google.subject"       = "assertion.sub"
    "attribute.repository" = "assertion.repository"
    "attribute.ref"        = "assertion.ref"
  }
  attribute_condition = "assertion.repository == '${var.release_github_repository}' && assertion.ref == '${var.release_github_ref}'"
  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
}

resource "google_service_account" "release" {
  count        = local.release ? 1 : 0
  account_id   = "${local.name}-sbp-release"
  display_name = "${local.name} SBP-DS release workflow"
}

resource "google_service_account_iam_member" "release_wif" {
  count              = local.release ? 1 : 0
  service_account_id = google_service_account.release[0].name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.github[0].name}/attribute.repository/${var.release_github_repository}"
}

resource "google_artifact_registry_repository_iam_member" "release" {
  for_each   = local.release ? { pbp = google_artifact_registry_repository.pbp, charts = google_artifact_registry_repository.charts } : {}
  location   = each.value.location
  repository = each.value.name
  role       = "roles/artifactregistry.writer"
  member     = "serviceAccount:${google_service_account.release[0].email}"
}

output "release_workload_identity_provider" {
  description = "env.yaml ci.gcpWorkloadIdentityProvider: the provider SBP-DS's release workflow authenticates through."
  value       = try(google_iam_workload_identity_pool_provider.github[0].name, null)
}

output "release_service_account" {
  description = "env.yaml ci.gcpServiceAccount: the service account SBP-DS's release workflow pushes as."
  value       = try(google_service_account.release[0].email, null)
}
