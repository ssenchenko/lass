# Foundational project setup: enable APIs and initialize Firebase. Run once per
# project; slow and requires elevated permissions, which is why it lives in bootstrap.

resource "google_project_service" "default" {
  project = var.gcp_project_id
  for_each = toset([
    "cloudbilling.googleapis.com",
    "cloudresourcemanager.googleapis.com",
    "firebase.googleapis.com",
    "serviceusage.googleapis.com",
    "secretmanager.googleapis.com",
    "firebaseapphosting.googleapis.com",
    "developerconnect.googleapis.com",
    "artifactregistry.googleapis.com",
    "run.googleapis.com",
    "iam.googleapis.com",
    "iamcredentials.googleapis.com",
  ])
  service = each.key

  # Keep the API enabled even if the resource is removed, to avoid breaking
  # dependents that still rely on it.
  disable_on_destroy = false
}

resource "time_sleep" "wait_for_api_enablement" {
  depends_on      = [google_project_service.default]
  create_duration = "30s"
}

resource "google_firebase_project" "default" {
  provider   = google-beta
  project    = var.gcp_project_id
  depends_on = [time_sleep.wait_for_api_enablement]
}
