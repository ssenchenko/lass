variable "gcp_project_id" {
  description = "Google Cloud project ID for this environment."
  type        = string
}

variable "github_repository" {
  description = "GitHub repository in <owner>/<repo> form (the repo App Hosting builds from)."
  type        = string
}

variable "region" {
  description = "Default Google Cloud region."
  type        = string
  default     = "us-central1"
}

variable "state_bucket" {
  description = "GCS bucket holding OpenTofu state (used to read the bootstrap stack's outputs)."
  type        = string
}

variable "bootstrap_state_prefix" {
  description = "State prefix of the bootstrap stack for this environment (e.g. bootstrap/dev)."
  type        = string
}

variable "hosting_site_id" {
  description = "Firebase Hosting site ID (also the App Hosting backend ID). Globally unique within the project; stable once created."
  type        = string
}
