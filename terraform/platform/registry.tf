resource "google_artifact_registry_repository" "functions_repository" {
  project       = var.gcp_project_id
  location      = var.region
  repository_id = "gcf-artifacts"
  format        = "DOCKER"
  description   = "Repository for Cloud Functions container images, managed by OpenTofu."

  cleanup_policies {
    id     = "keep-the-last-10-images"
    action = "KEEP"
    most_recent_versions {
      keep_count = 10
    }
  }
}
