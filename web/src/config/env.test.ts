import { afterEach, describe, expect, it, vi } from "vitest";

// env reads NEXT_PUBLIC_* once, when the module loads, so each case sets the
// variables first and imports a fresh copy.
async function loadEnv() {
  vi.resetModules();
  return (await import("./env")).env;
}

describe("env.turnstileSiteKey", () => {
  afterEach(() => {
    vi.unstubAllEnvs();
    vi.resetModules();
  });

  it("is the trimmed site key outside TEST_MODE", async () => {
    vi.stubEnv("NEXT_PUBLIC_TEST_MODE", "false");
    vi.stubEnv("NEXT_PUBLIC_TURNSTILE_SITE_KEY", "  0x4AAAAAAAsite  ");
    expect((await loadEnv()).turnstileSiteKey).toBe("0x4AAAAAAAsite");
  });

  it("is empty when no key is set", async () => {
    vi.stubEnv("NEXT_PUBLIC_TEST_MODE", "false");
    vi.stubEnv("NEXT_PUBLIC_TURNSTILE_SITE_KEY", "");
    expect((await loadEnv()).turnstileSiteKey).toBe("");
  });

  it("is empty in TEST_MODE even when a key is set", async () => {
    vi.stubEnv("NEXT_PUBLIC_TEST_MODE", "true");
    vi.stubEnv("NEXT_PUBLIC_TURNSTILE_SITE_KEY", "0x4AAAAAAAsite");
    expect((await loadEnv()).turnstileSiteKey).toBe("");
  });
});
