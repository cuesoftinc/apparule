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
const GLYPH = process.env.GLYPH === "1";
const GLYPH_SPEC = /(caption-glyph-contrast|walker-look)\.spec\.ts/;
const WEBKIT_SPECS =
  /(native-control|caption-clearance|layout-shift|reduce-motion-header|scrim-step|header-glass|runway-scene-alpha)\.spec\.ts/;

export default defineConfig({
  testDir: "./e2e",
  timeout: 60_000,
  fullyParallel: true,
  forbidOnly: !!process.env.CI,
  retries: process.env.CI ? 2 : 0,
  reporter: process.env.CI ? "github" : "list",
  use: {
    baseURL: `http://127.0.0.1:${PORT}`,
    trace: "on-first-retry",
  },
  // Chromium runs everything but the glyph-pixel contrast spec. WebKit runs the
  // rendered checks that differ by engine: Safari paints its own start-playback
  // control over a bare <video> and lays out, blurs and dithers differently.
  // The pixel measurements (the glyph contrast of the caption and the walker's
  // grain and light) render every event at several widths in two themes: they
  // are their own pair of projects (`GLYPH=1`, `npm run test:e2e:glyph`), with
  // no retries, run once per integration batch (about 4 minutes each with six
  // workers); the default run leaves them out.
  projects: GLYPH
    ? [
        {
          name: "glyph-chromium",
          use: { ...devices["Desktop Chrome"] },
          testMatch: GLYPH_SPEC,
          retries: 0,
        },
        {
          name: "glyph-webkit",
          use: { ...devices["Desktop Safari"] },
          testMatch: GLYPH_SPEC,
          retries: 0,
        },
      ]
    : [
        {
          name: "chromium",
          use: { ...devices["Desktop Chrome"] },
          testIgnore: GLYPH_SPEC,
        },
        {
          name: "webkit",
          use: { ...devices["Desktop Safari"] },
          testMatch: WEBKIT_SPECS,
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
    },
  },
});
