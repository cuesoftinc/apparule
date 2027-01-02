import { defineConfig, devices } from "@playwright/test";

/**
 * E2E harness — runs in TEST_MODE against the in-app mock server (org web
 * standard: Playwright journeys mirror design.md §8.4, TEST_MODE only).
 *
 * PW_PORT overrides the server port; each repo reserves its own default
 * lane so parallel local runs across sibling repos never collide. CI builds
 * first and runs against `next start`; local runs use the dev server.
 */
const PORT = Number(process.env.PW_PORT ?? 3311);
// The show media is served from R2 (web/src/components/landing/media.ts): the server and the specs read the same host, as the CI build does.
const MEDIA_URL = (process.env.NEXT_PUBLIC_MEDIA_URL ??=
  "https://staging-media.apparule.com");

export default defineConfig({
  testDir: "./e2e",
  timeout: 60_000,
  fullyParallel: true,
  forbidOnly: !!process.env.CI,
  retries: process.env.CI ? 2 : 0,
  reporter: process.env.CI ? "github" : "list",
  use: {
    baseURL: `http://127.0.0.1:${PORT}`,
    // The terms notice (until 25 January 2027) starts closed: the specs measure the pages without it, and terms-notice.spec.ts opens it.
    storageState: {
      cookies: [],
      origins: [
        {
          origin: `http://127.0.0.1:${PORT}`,
          localStorage: [{ name: "apparule.terms-2027-01-25", value: "1" }],
        },
      ],
    },
    trace: "on-first-retry",
  },
  // One project: Desktop Chrome, light, the desktop screen (the org's browser suites run no other).
  projects: [
    {
      name: "chromium",
      use: { ...devices["Desktop Chrome"], colorScheme: "light" },
    },
  ],
  webServer: {
    command: process.env.CI
      ? `npm run start -- -p ${PORT} --hostname 127.0.0.1`
      : `npm run dev -- -p ${PORT} --hostname 127.0.0.1`,
    url: `http://127.0.0.1:${PORT}/signin`,
    reuseExistingServer: !process.env.CI,
    // CI post-mortems: two runner-side server deaths (ERR_ABORTED
    // mid-suite) left no evidence — Playwright discards webServer
    // output unless piped; piping lands it in the report artifact.
    stdout: "pipe",
    stderr: "pipe",
    timeout: 120_000,
    env: {
      NEXT_PUBLIC_TEST_MODE: "true",
      NEXT_PUBLIC_MEDIA_URL: MEDIA_URL,
    },
  },
});
