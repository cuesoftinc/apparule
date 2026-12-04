// @vitest-environment node
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { register } from "./instrumentation";

const names = ["debug", "log", "info", "warn", "error"] as const;
const saved = Object.fromEntries(names.map((name) => [name, console[name]]));

let written: string[];

beforeEach(() => {
  written = [];
  vi.spyOn(process.stdout, "write").mockImplementation((chunk) => {
    written.push(String(chunk));
    return true;
  });
  vi.stubEnv("NEXT_RUNTIME", "nodejs");
  vi.stubEnv("K_SERVICE", "web");
  vi.stubEnv("LOG_LEVEL", "");
  vi.stubEnv("TRUSTED_PROXY_HOPS", "1");
  vi.stubEnv("CLIENT_ADDRESS_SECRET", "0123456789abcdef0123456789abcdef");
});

afterEach(() => {
  Object.assign(console, saved);
  vi.unstubAllEnvs();
  vi.restoreAllMocks();
});

function lines() {
  return written.map((line) => JSON.parse(line));
}

describe("server console on Cloud Run", () => {
  it("writes one JSON line per call with a Cloud Logging severity", async () => {
    await register();
    console.log("ready on %s", "8080");
    console.info("served");
    console.warn("slow");
    console.error("failed");
    expect(lines()).toEqual([
      { severity: "INFO", message: "ready on 8080" },
      { severity: "INFO", message: "served" },
      { severity: "WARNING", message: "slow" },
      { severity: "ERROR", message: "failed" },
    ]);
  });

  it("folds an error's stack into one line", async () => {
    await register();
    console.error(new Error("boom"));
    expect(written).toHaveLength(1);
    expect(written[0].trimEnd()).not.toContain("\n");
    expect(lines()[0].severity).toBe("ERROR");
    expect(lines()[0].message).toMatch(/^Error: boom\n\s+at /);
  });

  it("drops debug lines unless LOG_LEVEL is debug", async () => {
    await register();
    console.debug("detail");
    expect(written).toEqual([]);
    vi.stubEnv("LOG_LEVEL", "DEBUG");
    await register();
    console.debug("detail");
    expect(lines()).toEqual([{ severity: "DEBUG", message: "detail" }]);
  });

  it("keeps warnings and errors at LOG_LEVEL=warn", async () => {
    vi.stubEnv("LOG_LEVEL", "warn");
    await register();
    console.log("quiet");
    console.warn("slow");
    console.error("failed");
    expect(lines().map((line) => line.severity)).toEqual(["WARNING", "ERROR"]);
  });

  it("leaves the console alone off Cloud Run and on the edge runtime", async () => {
    vi.stubEnv("K_SERVICE", "");
    await register();
    vi.stubEnv("K_SERVICE", "web");
    vi.stubEnv("NEXT_RUNTIME", "edge");
    await register();
    expect(names.every((name) => console[name] === saved[name])).toBe(true);
  });
});

describe("address signing settings on Cloud Run", () => {
  it("logs one error for each missing setting", async () => {
    vi.stubEnv("TRUSTED_PROXY_HOPS", "");
    vi.stubEnv("CLIENT_ADDRESS_SECRET", "too-short");
    await register();
    const errors = lines();
    expect(errors.map((line) => line.severity)).toEqual(["ERROR", "ERROR"]);
    expect(errors[0].message).toMatch(/^TRUSTED_PROXY_HOPS /);
    expect(errors[1].message).toMatch(/^CLIENT_ADDRESS_SECRET /);
  });

  it("is silent when both are set", async () => {
    await register();
    expect(written).toEqual([]);
  });

  it("is not checked off Cloud Run", async () => {
    vi.stubEnv("K_SERVICE", "");
    vi.stubEnv("TRUSTED_PROXY_HOPS", "");
    vi.stubEnv("CLIENT_ADDRESS_SECRET", "");
    await register();
    expect(written).toEqual([]);
  });
});
