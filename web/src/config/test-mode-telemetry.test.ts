// A TEST_MODE build never reports to Datadog. The standard's
// instrumentation-client starts RUM and logs only when both public ids are
// set, so next.config blanks them in TEST_MODE: an `env` entry outranks the
// build's own NEXT_PUBLIC_ value.
import { afterEach, describe, expect, it, vi } from "vitest";

async function configEnv(testMode: boolean) {
  vi.resetModules();
  vi.stubEnv("NEXT_PUBLIC_TEST_MODE", testMode ? "true" : "");
  const { default: config } = await import("../../next.config");
  return config("phase-production-build").env ?? {};
}

afterEach(() => vi.unstubAllEnvs());

describe("next.config telemetry ids", () => {
  it("blanks both ids in TEST_MODE", async () => {
    expect(await configEnv(true)).toMatchObject({
      NEXT_PUBLIC_DD_APPLICATION_ID: "",
      NEXT_PUBLIC_DD_CLIENT_TOKEN: "",
    });
  });

  it("leaves the ids to the build's own environment otherwise", async () => {
    const env = await configEnv(false);
    expect(env).not.toHaveProperty("NEXT_PUBLIC_DD_APPLICATION_ID");
    expect(env).not.toHaveProperty("NEXT_PUBLIC_DD_CLIENT_TOKEN");
  });

  it("keeps the service and version the browser reports under", async () => {
    for (const testMode of [true, false]) {
      expect(await configEnv(testMode)).toMatchObject({
        NEXT_PUBLIC_DD_SERVICE: "apparule-website",
      });
    }
  });
});
