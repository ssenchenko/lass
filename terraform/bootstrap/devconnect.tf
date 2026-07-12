# Developer Connect GitHub connection. Creating it puts the connection in a PENDING
# state that a human must authorize once in the browser (see `next_steps` output and
# terraform/README.md) — which is why this is a bootstrap, not a CI, concern.

# Developer Connect service agent (P4SA) and the Secret Manager admin role it needs.
resource "google_project_service_identity" "devconnect_p4sa" {
  provider = google-beta
  project  = var.gcp_project_id
  service  = "developerconnect.googleapis.com"
}

resource "google_project_iam_member" "devconnect_secret_admin" {
  project = var.gcp_project_id
  role    = "roles/secretmanager.admin"
  member  = google_project_service_identity.devconnect_p4sa.member
}

resource "google_developer_connect_connection" "github" {
  provider      = google-beta
  project       = var.gcp_project_id
  location      = var.region
  connection_id = "github-connection"

  github_config {
    github_app = "FIREBASE"
  }

  depends_on = [google_project_iam_member.devconnect_secret_admin]
}

# Build service accounts need to fetch read tokens from Developer Connect so App
# Hosting can clone the connected repository during builds.
resource "google_project_iam_member" "cloudbuild_developerconnect_reader" {
  project = var.gcp_project_id
  role    = "roles/developerconnect.readTokenAccessor"
  member  = "serviceAccount:${data.google_project.project.number}@cloudbuild.gserviceaccount.com"
}

resource "google_project_iam_member" "appengine_developerconnect_reader" {
  project = var.gcp_project_id
  role    = "roles/developerconnect.readTokenAccessor"
  member  = "serviceAccount:${data.google_service_account.firebase_functions_sa.email}"
}
