# Partial backend config — bucket and prefix are supplied per environment via
#   tofu init -backend-config=../envs/<env>.platform.gcs.tfbackend
terraform {
  backend "gcs" {}
}
