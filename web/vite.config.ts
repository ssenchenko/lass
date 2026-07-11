import { paraglideVitePlugin } from "@inlang/paraglide-js";
import { sveltekit } from "@sveltejs/kit/vite";
import tailwindcss from "@tailwindcss/vite";
import { defineConfig } from "vite";
import devtoolsJson from "vite-plugin-devtools-json";

export default defineConfig({
  server: {
    // App Hosting emulator sets PORT; local dev still falls back to 5173.
    host: "0.0.0.0",
    port: Number(process.env.PORT) || 5173,
  },
  preview: {
    // App Hosting emulator sets PORT for production-like preview runs in CI.
    host: "0.0.0.0",
    port: Number(process.env.PORT) || 4173,
  },
  plugins: [
    tailwindcss(),
    sveltekit(),
    devtoolsJson(),
    paraglideVitePlugin({
      project: "./project.inlang",
      outdir: "./src/lib/paraglide",
    }),
  ],
  test: {
    expect: { requireAssertions: true },
    coverage: {
      provider: "v8",
      reporter: ["text", "html"],
      include: ["src/**/*.{ts,js,svelte}"],
      // Generated code, type-only, and test files are not meaningful coverage targets.
      exclude: ["src/**/*.{test,spec}.{ts,js}", "src/**/paraglide/**", "src/app.d.ts"],
      // No thresholds yet — this reports coverage but does not fail the build.
      // Add a `thresholds` block here once there is real application logic to cover.
    },
    projects: [
      {
        extends: "./vite.config.ts",
        test: {
          name: "server",
          environment: "node",
          include: ["src/**/*.{test,spec}.{js,ts}"],
          exclude: ["src/**/*.svelte.{test,spec}.{js,ts}"],
        },
      },
    ],
  },
});
