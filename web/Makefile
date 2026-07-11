# Quality gate for the web/ package.
#
# `make` (default target `all`) runs every check + the production build EXCEPT
# the integration tests, which require the Firebase emulator — run those with
# `make test-integ` once the emulator is up (see README.md).
#
# Assumes deps are installed (`make install`) and pnpm is available via Corepack
# (`corepack enable`). Node/pnpm versions are pinned by .nvmrc / packageManager.

.DEFAULT_GOAL := all
.PHONY: all install browsers prepare check lint test-unit test-coverage test-e2e test-integ build format format-check help

all: format check lint test-unit build ## Auto-format, then run all checks + build (no Firebase emulator)

install: ## Install dependencies exactly as CI does (frozen lockfile)
	pnpm install --frozen-lockfile

browsers: ## Install the Playwright browser (chromium) — run once before test-e2e / test-integ
	pnpm exec playwright install chromium

prepare: ## Generate Paraglide messages + SvelteKit types (also runs on `make install`)
	pnpm run prepare

check: prepare ## Typecheck + Svelte a11y (svelte-check, strict)
	pnpm check

lint: ## Lint + format check (Biome, plus Prettier for .svelte)
	pnpm lint

test-unit: prepare ## Unit tests (Vitest)
	pnpm test:unit -- --run

test-coverage: prepare ## Unit tests with a coverage report (no threshold; report in ./coverage)
	pnpm test:coverage

test-e2e: ## E2E tests (Playwright; builds + previews, no Firebase emulator)
	pnpm test:e2e

build: prepare ## Production build
	pnpm build

format: ## Auto-fix formatting + imports + safe lint (Biome + Prettier); mutates files
	pnpm format

format-check: ## Verify formatting only, no writes (what CI runs)
	pnpm format:check

test-integ: ## Integration tests — REQUIRES the Firebase emulator to be running
	pnpm test:integ

help: ## List available targets
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) \
		| sort \
		| awk 'BEGIN {FS = ":.*?## "} {printf "  \033[36m%-12s\033[0m %s\n", $$1, $$2}'
