# Partial backend config — bucket and prefix are supplied per environment via
#   tofu init -backend-config=../envs/<env>.bootstrap.gcs.tfbackend
terraform {
  backend "gcs" {}
}
