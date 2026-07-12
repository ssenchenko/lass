# Links the GitHub repository to the Developer Connect connection created in bootstrap.
resource "google_developer_connect_git_repository_link" "lass" {
  provider = google-beta
  project  = var.gcp_project_id
  location = var.region

  git_repository_link_id = "lass-repo-link"
  parent_connection      = data.terraform_remote_state.bootstrap.outputs.developer_connect_connection_id
  clone_uri              = "https://github.com/${var.github_repository}.git"
}
