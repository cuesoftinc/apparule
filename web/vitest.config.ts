import react from "@vitejs/plugin-react";
import tsconfigPaths from "vite-tsconfig-paths";
import { defineConfig } from "vitest/config";

/**
 * Vitest — the single unit/integration runner; tests co-locate under src/**.
 * jsdom by default (components); server-side suites pin
 * `@vitest-environment node` per file. `globals` enables RTL auto-cleanup.
 */
export default defineConfig({
  plugins: [react({ jsxImportSource: "@/i18n" }), tsconfigPaths()],
  test: {
    environment: "jsdom",
    // Repo-specific: localStorage needs a non-opaque origin — several
    // suites exercise absolute-URL reads.
    environmentOptions: { jsdom: { url: "http://localhost:3000" } },
    globals: true,
    setupFiles: ["./vitest.setup.ts"],
    // Several suites route every arrow or render whole screens (2 to 4 s alone); 5 s fails them under parallel load.
    testTimeout: 30_000,
    include: ["src/**/*.test.{ts,tsx}"],
    exclude: ["node_modules/**", "src/legacy/**", "e2e/**"],
    // `npm run test:coverage`: lines of the app's own source, held at a floor that only rises.
    coverage: {
      provider: "v8",
      include: ["src/**/*.{ts,tsx}"],
      exclude: [
        "src/**/*.test.{ts,tsx}",
        "src/**/*.d.ts",
        "src/**/*.dev.{ts,tsx}",
      ],
      reporter: ["text-summary", "json-summary"],
      thresholds: { lines: 20 },
    },
    // Repo-specific: no NEXT_PUBLIC_TEST_MODE here — suites assert the
    // TEST_MODE-unset defaults (analytics transport, GitHub-stars repo).
  },
});
