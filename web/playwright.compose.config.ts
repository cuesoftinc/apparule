import { defineConfig, devices } from "@playwright/test";

/**
 * Compose journey: the same customer and designer steps run against the in-app mock and against the compose stack,
 * and the divergence check compares the response shapes. STACK_API, STACK_UPLOADS, CUSTOMER_TOKEN and DESIGNER_TOKEN come from `make mint-session`.
 * PW_PORT overrides the server port; CI runs `next start`, local runs use the dev server.
 */
const PORT = Number(process.env.PW_PORT ?? 3311);
// The show media is served from R2 (web/src/components/landing/media.ts): the server and the specs read the same host.
const MEDIA_URL = (process.env.NEXT_PUBLIC_MEDIA_URL ??=
  "https://staging-media.apparule.com");

export default defineConfig({
  testDir: "./e2e-compose",
  timeout: 60_000,
  fullyParallel: true,
  forbidOnly: !!process.env.CI,
  retries: 0,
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
  projects: [{ name: "chromium", use: { ...devices["Desktop Chrome"] } }],
  webServer: {
    command: process.env.CI
      ? `npm run start -- -p ${PORT} --hostname 127.0.0.1`
      : `npm run dev -- -p ${PORT} --hostname 127.0.0.1`,
    url: `http://127.0.0.1:${PORT}/signin`,
    reuseExistingServer: !process.env.CI,
    stdout: "pipe",
    stderr: "pipe",
    timeout: 120_000,
    env: {
      NEXT_PUBLIC_TEST_MODE: "true",
      NEXT_PUBLIC_MEDIA_URL: MEDIA_URL,
    },
  },
});
