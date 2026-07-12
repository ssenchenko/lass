variable "gcp_project_id" {
  description = "Google Cloud project ID for this environment."
  type        = string
}

variable "github_repository" {
  description = "GitHub repository in <owner>/<repo> form (used for Workload Identity trust and Developer Connect)."
  type        = string
}

variable "region" {
  description = "Default Google Cloud region."
  type        = string
  default     = "us-central1"
}

variable "state_bucket" {
  description = "GCS bucket holding OpenTofu state. The CI service account is granted objectAdmin on it so it can run the platform stack."
  type        = string
}
