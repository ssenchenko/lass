# Consumed by the platform stack via terraform_remote_state, and by CI / operators.

output "next_steps" {
  description = "Authorize the Developer Connect GitHub App by following action_uri (one-time, manual)."
  value       = google_developer_connect_connection.github.installation_state
}

output "project_id" {
  description = "Google Cloud project ID."
  value       = var.gcp_project_id
}

output "region" {
  description = "Default region."
  value       = var.region
}

output "github_actions_service_account_email" {
  description = "Service account GitHub Actions impersonates."
  value       = google_service_account.github_actions_sa.email
}

output "workload_identity_provider" {
  description = "Full resource name of the Workload Identity provider (for google-github-actions/auth)."
  value       = google_iam_workload_identity_pool_provider.github_actions_provider.name
}

output "developer_connect_connection_id" {
  description = "Developer Connect connection ID the platform stack links repositories to."
  value       = google_developer_connect_connection.github.connection_id
}
