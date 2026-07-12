# TODO

Deviations from the standard toolchain that were accepted as temporary workarounds
during the `web/` pnpm + Biome migration. Each should be revisited when its
blocking condition clears.

## Pending — Pinned pnpm to v10 instead of latest

- **What:** `web/package.json` pins `"packageManager": "pnpm@10.34.5"` rather than
  the latest pnpm (11+). Tool config (`overrides`, `onlyBuiltDependencies`) lives in
  the `pnpm` field of `package.json`, and there is intentionally **no
  `pnpm-workspace.yaml`**.
- **When:** Revisit once either (a) pnpm again reads its config from `package.json`,
  or (b) Firebase App Hosting reliably builds that layout.
- **Why:** pnpm 11 stopped reading the `pnpm` field in `package.json` and forces
  those settings into a `pnpm-workspace.yaml`. That both violates the standard's
  "all tool config lives in package.json/tsconfig.json/biome.json" rule and risks
  the App Hosting workspace-detection build failure (firebase-tools#10435). Staying
  on pnpm 10 keeps `web/` a single package on App Hosting's supported path.
- **Status:** pending

## Pending — Prettier (prettier-plugin-svelte) for `.svelte` instead of Biome

- **What:** `.svelte` files are formatted by `prettier-plugin-svelte` (Prettier
  config in `package.json`); Biome formats/lints everything else. `eslint` /
  `eslint-plugin-svelte` were removed, so Svelte-specific linting and a11y now come
  from `svelte-check` (the Svelte compiler) rather than an ESLint plugin.
- **When:** Revisit once Biome's Svelte support is stable — control-flow-aware
  (`{#if}` / `{#each}`) and correctly indenting `<script>` blocks (on the Biome
  2026 roadmap). At that point drop Prettier and let Biome own `.svelte`.
- **Why:** The standard wants a single formatter/linter (Biome). Biome's current
  `.svelte` support (v2.5) is experimental: it de-indents `<script>` blocks to
  column 0 and does not understand Svelte template control flow. Keeping
  `prettier-plugin-svelte` preserves conventional Svelte output under the standard's
  "existing project" exception until Biome catches up.
- **Status:** pending

## Pending — Enforce a test coverage threshold

- **What:** Coverage tooling is set up (`pnpm test:coverage`, `@vitest/coverage-v8`,
  `test.coverage` in `vite.config.ts`) and reports, but there is **no threshold** and
  it is not part of the `make` default or CI gate.
- **When:** Add a `thresholds` block to `test.coverage` (and wire `test:coverage` into
  CI / the gate) once `web/` has real application logic and the browser/component
  test project (`vitest-browser-svelte`) is configured so `.svelte` components are
  covered meaningfully. Start modest and ratchet up.
- **Why:** The app is currently scaffolding with placeholder tests; a threshold now
  would be either trivially met or arbitrary. Coverage enforcement is only meaningful
  once there is code worth covering.
- **Status:** pending

## Pending — e2e canary auth + test-data handling

- **What:** The e2e canary (`test:e2e`) runs against the deployed Firebase preview
  channel, which uses the **real** Firebase project (Auth/Firestore). The current
  canary is read-only (home page renders), so it's safe. Once journeys need sign-in or
  writes, add a dedicated **test user** and **data cleanup** (or a scoped/ephemeral
  namespace) so canary runs don't pollute or cost against the real project.
- **When:** Before adding any e2e journey that authenticates or writes data.
- **Why:** A canary against real Firebase must stay cheap and side-effect-free;
  uncleaned test data and ad-hoc credentials would accumulate cost and risk.
- **Status:** pending

## Pending — Split the CI service account (deploy-only vs tofu-only)

- **What:** One SA (`github-actions-sa`) is shared by both CI workflows — the web
  deploy (`firebase-hosting-preview.yml`) and OpenTofu (`terraform.yml`) — so it holds
  the **union** of their permissions (deploy roles like `firebasehosting.admin` /
  `run.admin` AND the `tofuExecutor` custom role / state-bucket access). Split into two
  SAs, each scoped to one job: `github-deploy-sa` (deploy roles) and `github-tofu-sa`
  (`tofuExecutor` + state access). Define both in `bootstrap/identity.tf`, give each its
  own WIF `workloadIdentityUser` binding, add a second `SERVICE_ACCOUNT_*` repo secret,
  and point each workflow at its SA.
- **When:** When there's a team or untrusted contributors (the payoff scales with
  exposure). Low priority for a solo POC with trusted PRs.
- **Why:** Least privilege / blast-radius containment — a compromised deploy run
  couldn't rewrite IAM, secrets, or infra; a compromised tofu run couldn't deploy
  arbitrary Cloud Run services. Also a cleaner audit trail.
- **Status:** pending
