# Outputs from the bootstrap stack (WIF, CI SA, Developer Connect connection).
data "terraform_remote_state" "bootstrap" {
  backend = "gcs"
  config = {
    bucket = var.state_bucket
    prefix = var.bootstrap_state_prefix
  }
}

# Runtime service account for App Hosting (reads secrets, etc.). See note in
# bootstrap/data.tf about the legacy `@appspot` SA.
data "google_service_account" "firebase_functions_sa" {
  project    = var.gcp_project_id
  account_id = "${var.gcp_project_id}@appspot.gserviceaccount.com"
}
