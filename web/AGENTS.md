# web/AGENTS.md — SvelteKit + Firebase App Hosting (Authoritative)

This file defines how Codex should work in the `web/` package.
Follow these rules strictly. Do not guess defaults.

---

## Stack

- SvelteKit (Svelte 5) + TypeScript
- Adapter: `@sveltejs/adapter-node` (SSR Node app)
- Vite
- Tailwind CSS
- Firebase Hosting + Firebase App Hosting
- Local Firebase emulators run **in Docker** (preferred)
- Testing:
  - Vitest (node + browser projects)
  - Playwright (browser provider for Vitest + standalone E2E)

---

## Runtime & Deployment (Firebase App Hosting)

Source of truth: `apphosting.yaml`

- runtime: `nodejs22`
- runCommand: `node build/index.js`

Rules:

- Treat this as a **Node SSR app**, not static.
- Do NOT change runtime, adapter, or runCommand unless explicitly requested.
- Keep Node 22 consistent across:
  - App Hosting runtime
  - Docker (`node:22`)
  - CI

---

## Commands (run from `web/`)

Source of truth: `package.json`

### Toolchain

- Package manager: **pnpm**, pinned by the `packageManager` field. Do NOT use
  `npm`/`yarn`. Run `corepack enable` once; it installs the exact pinned pnpm.
- Node: pinned in `.nvmrc` (`nvm use`).
- Formatting + linting: **Biome** (`biome.json`) for `.ts`/`.js`/`.json`/`.css`;
  **prettier-plugin-svelte** (config in `package.json`) for `.svelte` files only.
- Type checking + Svelte a11y: `svelte-check`.

### Development & build

- Dev: `pnpm dev` (vite dev)
- Build: `pnpm build`
- Preview (prod-like): `pnpm preview`

### Quality

- Typecheck: `pnpm check` — `svelte-check` (`.svelte` types + a11y) **then** `tsc --noEmit` (strict `.ts`). Both are needed: svelte-check checks `.svelte` that tsc can't, and tsc catches strict `.ts` errors (e.g. implicit `any`) that svelte-check misses.
- Format check: `pnpm format:check` (Biome + Prettier `.svelte`, no writes — CI runs this)
- Lint: `pnpm lint` (`biome check` linter + import assist, formatter disabled — formatting is covered by the format check)
- Format (fix): `pnpm format` (`biome check --write .` + `prettier --write` on `.svelte`; also fixes imports and applies safe lint fixes)

### Tests

- Unit tests (Vitest): `pnpm test:unit`
- Coverage report (Vitest v8, **no threshold** — reports only, does not block): `pnpm test:coverage` → `./coverage`
- E2E tests (Playwright): `pnpm test:e2e`
- Full suite: `pnpm test` (unit + e2e)

### Test tiers — pick the right one

Three tiers, each with a distinct purpose. Put every new test in exactly one; do not
duplicate a concern across tiers.

1. **Unit (Vitest)** — pure logic, components, load functions, actions, endpoint
   handlers. Fast, no network, no server. This is where the **bulk** of coverage
   lives. Prefer pushing logic here rather than into e2e/integ.
2. **E2E canary (`test:e2e`, `playwright.config.ts`)** — a few lightweight, high-signal
   user journeys. In CI it runs **after deploy against the live Firebase preview
   channel** (`E2E_BASE_URL`, exported by the deploy/comment step); locally it falls
   back to a hermetic `pnpm build && pnpm preview` (port 4173).
   - MUST test: critical happy-path journeys end-to-end against the deployed app.
     Touching Auth/Firestore is allowed when a journey requires it (e.g. sign-in) —
     the guardrail is weight/cost, not "no Firebase".
   - MUST NOT: do heavy, exhaustive, or costly work. The preview channel is the **real**
     Firebase project — keep tests read-mostly and cheap, never run up spend, and clean
     up any data created. Exhaustive/edge-case/data-heavy coverage goes to unit + integ.
   - Owns every spec in `e2e/` **except** `apphosting.emulator.test.ts`
     (enforced by `testIgnore`).
3. **Integration (`test:integ`, `playwright.apphosting.config.ts`)** — the app under
   the **Firebase App Hosting emulator** (port 5002) wired to the Auth + Firestore
   emulators; requires `docker compose up`. In CI it runs **before deploy**.
   - MUST test: behavior that only appears under the real deploy runtime — App
     Hosting env/SSR, and Auth/Firestore integration **against the emulators**. This is
     the tier for deep/exhaustive backend coverage (emulators are local and free).
   - MUST NOT: point at a real Firebase project or run paid/production Firebase
     operations — emulators only.
   - Owns only `e2e/apphosting.emulator.test.ts` (via `testMatch`).

### Definition of “done”

Before finishing a task:

1. `pnpm check`
2. `pnpm lint`
3. `pnpm test:unit`
4. `pnpm build`
5. `pnpm test:e2e` **if** the change affects routing, UI flows, auth, or data

If you skip any step (e.g. E2E), say so explicitly and why.

---

## SvelteKit architecture rules

Source of truth: `svelte.config.js`

- Adapter: `@sveltejs/adapter-node`
- `kit.paths.assets` is `""`

Rules:

- Keep route modules thin (`src/routes/**`).
- Server-only code goes in:
  - `+page.server.ts`
  - `+layout.server.ts`
  - `src/lib/server/**`
- Reusable components: `src/lib/components/**`
- Shared utilities: `src/lib/**`
- Never import server-only code into client components.

---

## TypeScript rules

Source of truth: `tsconfig.json`

- `strict: true`
- `moduleResolution: "bundler"`
- `allowJs: true` + `checkJs: true`

Rules:

- No `any`.
- JS files are type-checked — keep them clean.
- Use ESM-friendly imports.
- Keep filename casing consistent.

---

## Vite & plugins

Source of truth: `vite.config.ts`

Plugins in use:

- `@sveltejs/kit/vite`
- Tailwind
- `vite-plugin-devtools-json`
- Paraglide i18n:
  - project: `./project.inlang`
  - output: `./src/lib/paraglide`

Rules:

- Do not move/rename `project.inlang` or `src/lib/paraglide` without updating config.
- Follow existing Paraglide/i18n patterns when adding strings or routes.

---

## Firebase configuration

Source of truth: `firebase.json`

### Hosting

- `hosting.source`: `.`
- `frameworksBackend.region`: `us-central1`

### Emulators

- apphosting:
  - port: `5002`
  - rootDirectory: `./`
  - startCommand: `pnpm dev`
- auth: `9099`
- firestore: `8080`
- UI: enabled
- `singleProjectMode: true`

---

## Firebase emulators (Docker-based) — REQUIRED local workflow

Source of truth:

- `Dockerfile`
- `compose.yaml`
- `emulators.sh`

### How to run

From `web/`:

```bash
docker compose up --build
```
