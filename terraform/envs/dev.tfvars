# Common variable values for the `dev` environment (used by BOTH stacks).
gcp_project_id    = "learning-assistant-poc"
github_repository = "ssenchenko/lass"
region            = "us-central1"

# Backend state bucket (created once, out of band — see terraform/README.md).
state_bucket = "learning-assistant-poc-tfstate"
