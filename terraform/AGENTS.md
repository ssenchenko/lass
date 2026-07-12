# terraform/AGENTS.md — IaC rules

Tooling is **OpenTofu** (`tofu`), not Terraform. Two stacks: `bootstrap/` (manual,
run-once per env) and `platform/` (CI-managed). See `README.md`.

## Stacks — which one gets a change

- **`platform/`** — anything CI applies on every push: hosting, App Hosting backend +
  traffic, repo link, Artifact Registry, secret containers + accessor IAM. This is the
  default place for app-infra changes.
- **`bootstrap/`** — foundational, run-once, elevated: API enablement, Firebase project,
  the CI service account + Workload Identity, the `tofuExecutor` custom role, the
  Developer Connect connection. Change only when the foundation genuinely changes;
  applying it is a **manual, human** step (never CI).

## Safety
- Minimal changes; be explicit about what resources will change.
- **Never** put secret values in `.tf` or state. OpenTofu manages secret *containers*;
  versions are added out of band (`gcloud secrets versions add`). Do not add
  `google_secret_manager_secret_version` with `secret_data`.
- Don't expand the CI service account's roles or the `tofuExecutor` role without
  justification (least privilege).
- Don't change backend config (`backend.tf` / `envs/*.tfbackend`) unless required.
- `platform` depends on `bootstrap` via `terraform_remote_state` — don't duplicate
  bootstrap resources into `platform`.

## Commands (run from the stack dir, e.g. `terraform/platform/`)
- Format (whole tree, from `terraform/`): `tofu fmt -recursive`
- Init: `tofu init -backend-config=../envs/<env>.<stack>.gcs.tfbackend`
- Validate: `tofu validate`
- Plan (platform): `tofu plan -var-file=../envs/<env>.tfvars -var-file=../envs/<env>.platform.tfvars`
- Plan (bootstrap): `tofu plan -var-file=../envs/<env>.tfvars`

Config-only checks need no cloud auth: `tofu init -backend=false && tofu validate`.

## Multi-env
- Per-env values live in `envs/<env>.*`. Adding an env = new `envs/<env>.*` files;
  never hardcode project IDs / regions in `.tf`.
