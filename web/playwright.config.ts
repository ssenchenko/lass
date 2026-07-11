import { defineConfig } from "@playwright/test";

// e2e is a lightweight canary. In CI it runs against the deployed Firebase preview
// channel (E2E_BASE_URL, set after the deploy step). Locally, with no E2E_BASE_URL,
// it falls back to a hermetic `pnpm build && pnpm preview` server.
const baseURL = process.env.E2E_BASE_URL;

export default defineConfig({
  testDir: "e2e",
  // Emulator/integration specs are owned by playwright.apphosting.config.ts
  // (test:integ). Keep them out of the canary e2e run.
  testIgnore: "apphosting.emulator.test.ts",
  use: {
    baseURL: baseURL ?? "http://localhost:4173",
  },
  // Only spin up a local server when we are NOT pointed at a deployed URL.
  webServer: baseURL
    ? undefined
    : {
        command: "pnpm build && pnpm preview",
        port: 4173,
      },
});
