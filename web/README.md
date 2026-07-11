# Web App

SvelteKit web app deployed with Firebase App Hosting.

## Runtime

- App Hosting runtime: Node 22 (`apphosting.yaml`)
- Local emulator base image: `ghcr.io/ssenchenko/lass-web-emulator-base:node22-java21`
- Emulator app image: `web/Dockerfile` (installs app deps, uses the base image above)

## Prerequisites

- Docker Desktop (recommended local workflow for Firebase emulators)
- Node.js 22 — the exact version is pinned in `web/.nvmrc` (`nvm use`)
- pnpm — do not install it globally; run `corepack enable` once and it will
  use the exact version pinned in `package.json`'s `packageManager` field

## Development Workflow

All commands run from `web/`. Run `make help` to list every target.

### 1. First-time setup

```sh
nvm use            # Node version pinned in .nvmrc
corepack enable    # activates the pnpm version pinned in package.json
make install       # pnpm install --frozen-lockfile
make browsers      # one-time Playwright browser (only needed for e2e / integ)
```

### 2. Everyday development

Run the SvelteKit dev server with hot reload:

```sh
pnpm dev           # http://localhost:5173
```

When you need the Firebase emulators (Auth, Firestore, App Hosting), run them in
Docker instead — with file sync for fast iteration:

```sh
docker compose up --build --watch
```

See [Firebase Emulators (Docker)](#firebase-emulators-docker) for endpoints and details.

### 3. Before committing — the quality gate

`make` (the default target) runs the full local gate and **auto-formats first**, so
it may modify files:

```sh
make               # format → check → lint → test-unit → build
```

Run any step on its own:

| Command             | What it does                                             |
| ------------------- | ------------------------------------------------------- |
| `make format`       | Auto-fix formatting, imports, safe lint (Biome + Prettier) |
| `make format-check` | Verify formatting only, no writes (what CI runs)        |
| `make check`        | Typecheck — `svelte-check` + `tsc --noEmit` (strict)    |
| `make lint`         | Lint + import order (Biome)                              |
| `make test-unit`    | Unit tests (Vitest)                                     |
| `make test-coverage`| Unit tests + coverage report in `./coverage`            |
| `make build`        | Production build                                        |

### 4. End-to-end & integration tests

Two Playwright suites run disjoint specs at different points in the pipeline — keep
new tests in the right one:

- **`test-e2e` — lightweight canary.** A few critical user journeys — the happy paths
  a canary / synthetic monitor would check. In CI it runs **after deploy, against the
  live Firebase preview channel** (`E2E_BASE_URL`); locally it falls back to a hermetic
  `pnpm build && pnpm preview` on port 4173.
  - _Do:_ verify key journeys work end to end against the real deployed app. Touching
    Auth/Firestore is fine when a journey needs it (e.g. sign-in).
  - _Don't:_ do heavy, exhaustive, or costly work. The preview channel hits the **real**
    Firebase project, so keep tests read-mostly and cheap, never run up spend, and never
    leave test data behind. Push edge cases and data-heavy scenarios to unit + integ.
  - Specs: everything in `e2e/` **except** `apphosting.emulator.test.ts`.
- **`test-integ` — deep integration (emulators).** Runs against the Firebase App Hosting
  emulator (port 5002) + Auth/Firestore emulators. Docker-bound, slower. In CI it runs
  **before deploy**.
  - _Do:_ thoroughly exercise backend integration and the deploy runtime — App Hosting
    env/SSR, Auth/Firestore flows, edge cases, data operations — freely, since the
    emulators are local and free.
  - _Don't:_ point at a real/paid Firebase project. Emulators only. Push detailed logic
    coverage down into unit tests.
  - Specs: `e2e/apphosting.emulator.test.ts` only.

Both need the Playwright browser (`make browsers`, once).

Run e2e locally against the hermetic preview build, or point it at any deployment:

```sh
make test-e2e                                          # pnpm preview on :4173
E2E_BASE_URL=https://<channel>.web.app pnpm test:e2e   # a deployed URL
```

Integration tests need the emulators running first:

```sh
docker compose up --build     # terminal 1: emulators
make test-integ               # terminal 2: tests against http://127.0.0.1:5002
```

In CI, integ runs against the emulators (via the Firebase CLI) **before** deploy, and
e2e runs as a canary against the deployed preview channel **after** deploy:

```sh
firebase emulators:exec --config firebase.ci.json --project learning-assistant-poc \
  --only apphosting,auth,firestore "pnpm test:integ"
```

## Firebase Emulators (Docker)

This repository uses Docker as the source of truth for local emulator runs.

From `web/`:

```sh
docker compose up --build
```

The compose file builds `web/Dockerfile` with:

- `FIREBASE_EMULATOR_BASE_IMAGE=ghcr.io/ssenchenko/lass-web-emulator-base:node22-java21`

Override base image (optional):

```sh
FIREBASE_EMULATOR_BASE_IMAGE=ghcr.io/ssenchenko/lass-web-emulator-base:sha-<digest-or-sha> docker compose up --build
```

Expected endpoints:

- App Hosting: [http://127.0.0.1:5002](http://127.0.0.1:5002)
- Auth emulator: [http://127.0.0.1:9099](http://127.0.0.1:9099)
- Firestore emulator: [http://127.0.0.1:8080](http://127.0.0.1:8080)
- Emulator UI: [http://127.0.0.1:4000](http://127.0.0.1:4000)

Stop:

```sh
docker compose down
```

Stop and remove volumes:

```sh
docker compose down -v
```

### Docker hot-swap (file sync)

For fast local iteration without rebuilding the image manually:

```sh
docker compose up --build --watch
```

What hot-swap does in this repo:

- Syncs source file changes into `/app` in the running container
- Ignores `node_modules`, `.svelte-kit`, `build`, `.git`, and `.DS_Store`
- Rebuilds the image automatically when `package.json` or `pnpm-lock.yaml` changes

### Bootstrap base image locally (optional)

If GHCR base image is not published yet, build and tag it locally:

```sh
docker build -f docker/firebase-emulator-base.Dockerfile -t ghcr.io/ssenchenko/lass-web-emulator-base:node22-java21 .
```

## CI Pipeline

Workflow: `.github/workflows/firebase-hosting-preview.yml`. Runs on **pull requests to
`main`** and on **pushes to `main`** (post-merge safety net) that touch `web/**`
(doc-only changes to `README.md` / `AGENTS.md` are skipped). Superseded PR runs are
cancelled automatically (`concurrency`); each job has its own timeout.

It's four jobs wired by `needs`, so failures surface in parallel and the deploy is a
separate concern from validation:

```
quality (format · lint · typecheck · unit · build — in parallel)
      │
      ▼
integration (Firebase emulators)          gate (PR + secrets present?)
      │                                      │
      └──────────────┬───────────────────────┘
                     ▼
        preview (deploy channel + e2e canary)   ← PRs with secrets only
```

1. **`quality`** — a matrix of independent checks that run **in parallel** with
   `fail-fast: false`, so a bad format *and* a failing test both report in one run
   (not one-at-a-time): `format:check`, `lint`, `check` (`svelte-check` + `tsc`),
   `test:unit`, `build`. Same checks as local `make`.
2. **`integration`** (`test:integ`) — the app under the Firebase **emulators** (App
   Hosting + Auth + Firestore). `needs: quality`, so the emulators (and Java) only
   spin up once the cheap checks pass. No secrets → runs on PRs and pushes to `main`.
3. **`gate`** — computes one boolean: deploy only on a **PR** whose run has cloud
   secrets (absent on fork/Dependabot PRs). Exists because secrets can't be read in a
   job-level `if`.
4. **`preview`** — `needs: [quality, integration, gate]` and `if: gate says deploy`.
   Deploys a per-PR Firebase Hosting channel (`pr-<n>`, expires 1h), comments the URL,
   then runs the **e2e canary** (`test:e2e`) against the just-deployed URL.

### What blocks what

- `preview` **can't start until `quality` and `integration` are green** (explicit
  `needs`) — a broken app never reaches a preview channel.
- Within `quality`, the shards are independent, so one failing check doesn't hide the
  others.
- The canary runs **after** the URL is posted, so you still get the link to inspect a
  failing deploy.

### Which runs get the deploy + canary

The `gate` job (used by `preview`'s `if`) resolves to three cases — deploy needs the
cloud secrets `WORKLOAD_IDENTITY_PROVIDER`, `SERVICE_ACCOUNT`, `GCP_PROJECT_ID`:

- **Same-repo PRs** — full pipeline, including deploy + canary.
- **Fork / Dependabot PRs** — no secrets, so `preview` is skipped entirely. `quality`
  and `integration` still run and gate the PR.
- **Push to `main`** — `quality` + `integration` only; `preview` is skipped by design
  (no preview channel for `main`).

Coverage (`test:coverage`) is **not** part of CI — it is an opt-in local report.

## Firebase App Hosting Setup

If App Hosting is not initialized yet in this repo:

```sh
firebase init apphosting
```

This creates `firebase.json` and `.firebaserc`.

If Terraform already manages the backend, import the created backend:

```sh
terraform import google_firebase_app_hosting_backend.default projects/your-project-id/backends/your-backend-id
```
