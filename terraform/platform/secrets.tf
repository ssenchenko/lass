# Secret CONTAINERS only. Values (secret versions) are intentionally NOT managed here
# so they never land in OpenTofu state. Add versions out-of-band, e.g.:
#
#   printf %s "$GOOGLE_API_KEY_VALUE" | \
#     gcloud secrets versions add GOOGLE_API_KEY --project=<project> --data-file=-
#
# The App Hosting runtime service account is granted accessor on each secret.

resource "google_secret_manager_secret" "google_api_key" {
  project   = var.gcp_project_id
  secret_id = "GOOGLE_API_KEY"

  replication {
    auto {}
  }
}

resource "google_secret_manager_secret" "google_cse_id" {
  project   = var.gcp_project_id
  secret_id = "GOOGLE_CSE_ID"

  replication {
    auto {}
  }
}

resource "google_secret_manager_secret_iam_member" "google_api_key_access" {
  project   = google_secret_manager_secret.google_api_key.project
  secret_id = google_secret_manager_secret.google_api_key.secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${data.google_service_account.firebase_functions_sa.email}"
}

resource "google_secret_manager_secret_iam_member" "google_cse_id_access" {
  project   = google_secret_manager_secret.google_cse_id.project
  secret_id = google_secret_manager_secret.google_cse_id.secret_id
  role      = "roles/secretmanager.secretAccessor"
  member    = "serviceAccount:${data.google_service_account.firebase_functions_sa.email}"
}
