# Infrastructure (OpenTofu)

Infrastructure for LASS, managed with **OpenTofu**, split into two stacks:

| Stack        | Who runs it            | When                     | Contents |
| ------------ | ---------------------- | ------------------------ | -------- |
| `bootstrap/` | A human with admin     | Once per project/env     | APIs, Firebase project, CI service account + Workload Identity, custom `tofuExecutor` role, Developer Connect connection |
| `platform/`  | CI (`github-actions-sa`) | Every push to `main`     | Hosting site, App Hosting backend + traffic, repo link, Artifact Registry, secret containers + accessor IAM |

`bootstrap` exists to break the chicken-and-egg problem: CI authenticates *as* the
service account and Workload Identity pool that `bootstrap` creates, so CI cannot
create them itself. `platform` reads `bootstrap`'s outputs via `terraform_remote_state`.

```
terraform/
  bootstrap/   platform/
  envs/
    dev.tfvars                    # common vars (both stacks)
    dev.platform.tfvars           # platform-only vars
    dev.bootstrap.gcs.tfbackend   # backend: bucket + prefix bootstrap/dev
    dev.platform.gcs.tfbackend    # backend: bucket + prefix platform/dev
```

## Prerequisites (once per project)

1. `gcloud` installed; `gcloud auth application-default login` for local runs.
2. A GCS bucket for state (referenced by `envs/*.gcs.tfbackend` and `state_bucket`):
   ```bash
   gcloud storage buckets create gs://learning-assistant-poc-tfstate \
     --project=learning-assistant-poc --location=us-central1 --uniform-bucket-level-access
   gcloud storage buckets update gs://learning-assistant-poc-tfstate --versioning
   ```

## Bootstrap a new environment (manual, once)

From `terraform/bootstrap/` (example: `dev`):

```bash
tofu init  -backend-config=../envs/dev.bootstrap.gcs.tfbackend
tofu apply -var-file=../envs/dev.tfvars
```

Then **authorize the Developer Connect GitHub App** (one-time, manual):

```bash
tofu output -json next_steps   # open the action_uri and authorize the app
```

Wire the CI secrets in GitHub (repo Settings → Secrets and variables → Actions) from
the bootstrap outputs:

```bash
tofu output workload_identity_provider          # → secret WORKLOAD_IDENTITY_PROVIDER
tofu output github_actions_service_account_email # → secret SERVICE_ACCOUNT
```

## Platform stack

CI applies it automatically (plan on PR, apply on push to `main`, gated by the `dev`
GitHub Environment). To run it locally from `terraform/platform/`:

```bash
tofu init  -backend-config=../envs/dev.platform.gcs.tfbackend
tofu plan  -var-file=../envs/dev.tfvars -var-file=../envs/dev.platform.tfvars
tofu apply -var-file=../envs/dev.tfvars -var-file=../envs/dev.platform.tfvars
```

## Secret values (out of state, by design)

OpenTofu manages the secret **containers** (`GOOGLE_API_KEY`, `GOOGLE_CSE_ID`) but not
their **values**, so no secret ever lands in state. Add versions out of band:

```bash
printf %s "$GOOGLE_API_KEY_VALUE" | \
  gcloud secrets versions add GOOGLE_API_KEY --project=learning-assistant-poc --data-file=-
printf %s "$GOOGLE_CSE_ID_VALUE" | \
  gcloud secrets versions add GOOGLE_CSE_ID  --project=learning-assistant-poc --data-file=-
```

> The app does not yet consume these secrets (`web/apphosting.yaml` has no `env`/`secret`
> wiring). Add that when they're actually used.

## Add another environment (e.g. `prod`)

1. Copy the four `envs/dev.*` files to `envs/prod.*` and edit project/bucket/prefixes.
2. `tofu apply` the `bootstrap` stack for `prod`, authorize the GitHub App, set its secrets.
3. Point a `platform` apply (or a new CI env/matrix entry) at the `prod` files.
