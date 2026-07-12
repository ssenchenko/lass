resource "google_firebase_web_app" "default" {
  provider     = google-beta
  project      = var.gcp_project_id
  display_name = "web-editor"
}

resource "google_firebase_hosting_site" "default" {
  provider = google-beta
  project  = var.gcp_project_id
  site_id  = var.hosting_site_id
}

resource "google_firebase_app_hosting_backend" "default" {
  project          = var.gcp_project_id
  location         = var.region
  backend_id       = google_firebase_hosting_site.default.site_id
  display_name     = "web-editor"
  serving_locality = "GLOBAL_ACCESS"
  app_id           = google_firebase_web_app.default.app_id
  service_account  = data.google_service_account.firebase_functions_sa.email

  codebase {
    repository     = google_developer_connect_git_repository_link.lass.name
    root_directory = "/web"
  }
}

resource "google_firebase_app_hosting_traffic" "default" {
  project  = google_firebase_app_hosting_backend.default.project
  location = google_firebase_app_hosting_backend.default.location
  backend  = google_firebase_app_hosting_backend.default.backend_id

  rollout_policy {
    codebase_branch = "main"
  }
}
