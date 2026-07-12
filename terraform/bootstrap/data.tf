data "google_project" "project" {
  project_id = var.gcp_project_id
}

# Default App Engine service account. Firebase App Hosting builds may use it, so it
# is granted Developer Connect read access below. NOTE: this legacy `@appspot` SA is
# being phased out on GCP; revisit whether App Hosting should use a dedicated compute
# service account instead.
data "google_service_account" "firebase_functions_sa" {
  project    = var.gcp_project_id
  account_id = "${var.gcp_project_id}@appspot.gserviceaccount.com"
}
