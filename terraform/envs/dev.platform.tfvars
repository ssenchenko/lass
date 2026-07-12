# platform-only vars for `dev`. Apply with BOTH files:
#   tofu plan -var-file=../envs/dev.tfvars -var-file=../envs/dev.platform.tfvars
bootstrap_state_prefix = "bootstrap/dev"

# Existing live site (was random-suffixed under the old setup). Keep it to reuse the
# current App Hosting backend without recreating it.
hosting_site_id = "web-editor-16z29933"
