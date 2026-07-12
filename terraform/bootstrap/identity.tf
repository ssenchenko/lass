# CI identity: the service account GitHub Actions impersonates (via Workload Identity)
# to run the platform stack and deploy the app. Created here in bootstrap because CI
# cannot create the very identity it authenticates as.

resource "google_service_account" "github_actions_sa" {
  project      = var.gcp_project_id
  account_id   = "github-actions-sa"
  display_name = "GitHub Actions Service Account"
}

# --- Workload Identity Federation for GitHub Actions ---

resource "google_iam_workload_identity_pool" "github_actions_pool" {
  project                   = var.gcp_project_id
  workload_identity_pool_id = "github-actions-pool-v2"
  display_name              = "GitHub Actions Pool v2"
}

resource "google_iam_workload_identity_pool_provider" "github_actions_provider" {
  project                            = var.gcp_project_id
  workload_identity_pool_id          = google_iam_workload_identity_pool.github_actions_pool.workload_identity_pool_id
  workload_identity_pool_provider_id = "github-actions-provider-v2"
  display_name                       = "GitHub Actions Provider v2"

  attribute_mapping = {
    "google.subject"       = "assertion.sub"
    "attribute.actor"      = "assertion.actor"
    "attribute.repository" = "assertion.repository"
  }
  attribute_condition = "attribute.repository == \"${var.github_repository}\""

  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
}

# Only tokens from this repository may impersonate the CI service account.
resource "google_service_account_iam_member" "github_actions_workload_identity_user" {
  service_account_id = google_service_account.github_actions_sa.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.github_actions_pool.name}/attribute.repository/${var.github_repository}"
}

# --- Custom OpenTofu executor role (was bootstrap.sh + role-definition.yaml) ---

resource "google_project_iam_custom_role" "tofu_executor" {
  project     = var.gcp_project_id
  role_id     = "tofuExecutor"
  title       = "OpenTofu Executor Role"
  description = "Permissions the CI service account needs to run the platform stack."
  permissions = [
    # Manage IAM policies for other resources
    "resourcemanager.projects.setIamPolicy",
    "secretmanager.secrets.getIamPolicy",
    "iam.serviceAccounts.getIamPolicy",
    # Use services (Firebase, Cloud Run, etc.)
    "serviceusage.services.use",
    # Manage secrets (containers only; values are added out-of-band)
    "secretmanager.secrets.get",
    "secretmanager.secrets.create",
    "secretmanager.secrets.update",
    "secretmanager.secrets.delete",
    "secretmanager.versions.access",
    "secretmanager.versions.get",
    # Firebase and App Hosting
    "firebase.projects.get",
    "firebase.projects.update",
    "firebaseapphosting.backends.get",
    "firebaseapphosting.traffic.get",
    "firebaseapphosting.traffic.list",
    # Cloud Run
    "run.services.get",
    "run.services.update",
    # Artifact Registry
    "artifactregistry.repositories.get",
    "artifactregistry.repositories.update",
    "artifactregistry.repositories.list",
    # Developer Connect
    "developerconnect.connections.get",
    "developerconnect.connections.list",
    "developerconnect.gitRepositoryLinks.get",
    "developerconnect.gitRepositoryLinks.list",
  ]
}

# --- Project roles granted to the CI service account ---
# Predefined roles the app-deploy + tofu workflows need. Keys are static so the plan
# is determinable; the custom role (a computed id) is a separate resource below.
resource "google_project_iam_member" "github_actions_sa" {
  for_each = toset([
    "roles/firebasehosting.admin",
    "roles/firebaseapphosting.viewer",
    "roles/firebaseextensions.viewer",
    "roles/cloudfunctions.admin",
    "roles/run.admin",
    "roles/iam.serviceAccountUser",
    "roles/developerconnect.viewer",
  ])
  project = var.gcp_project_id
  role    = each.key
  member  = "serviceAccount:${google_service_account.github_actions_sa.email}"
}

resource "google_project_iam_member" "github_actions_sa_tofu_executor" {
  project = var.gcp_project_id
  role    = google_project_iam_custom_role.tofu_executor.id
  member  = "serviceAccount:${google_service_account.github_actions_sa.email}"
}

# The CI service account reads/writes platform state in the backend bucket.
resource "google_storage_bucket_iam_member" "github_actions_state" {
  bucket = var.state_bucket
  role   = "roles/storage.objectAdmin"
  member = "serviceAccount:${google_service_account.github_actions_sa.email}"
}
