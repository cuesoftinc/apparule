// @vitest-environment node
import { NextRequest } from "next/server";
import { afterEach, describe, expect, it, vi } from "vitest";
import { proxy } from "./proxy";

afterEach(() => vi.unstubAllEnvs());

const ask = (host: string) =>
  proxy(
    new NextRequest("http://internal:8080/", {
      headers: host ? { "x-forwarded-host": host } : {},
    }),
  );

describe("the noindex proxy", () => {
  it("leaves the deployment's own host alone", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    for (const host of ["apparule.com", ""]) {
      const res = ask(host);
      expect(res.headers.get("x-robots-tag")).toBeNull();
      expect(res.headers.get("cache-control")).toBeNull();
    }
  });

  it("marks any other host noindex and keeps that answer out of shared caches, so a spoofed host cannot poison the real one", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    for (const host of [
      "staging.apparule.com",
      "evil.test",
      "localhost:3000",
    ]) {
      const res = ask(host);
      expect(res.headers.get("x-robots-tag")).toBe("noindex, nofollow");
      expect(res.headers.get("cache-control")).toBe("private, no-store");
    }
  });

  it("stays out of the link cards and static files", async () => {
    const { config } = await import("./proxy");
    const re = new RegExp(`^${config.matcher[0]}$`);
    expect(re.test("/og/p/abc")).toBe(false);
    expect(re.test("/_next/static/x.js")).toBe(false);
    expect(re.test("/brand/mark.svg")).toBe(false);
    expect(re.test("/og-image.png")).toBe(false);
    expect(re.test("/landing/store/google-play.png")).toBe(false);
    expect(re.test("/p/abc")).toBe(true);
    expect(re.test("/u/ada.eze")).toBe(true);
    expect(re.test("/u/mark.svg.x")).toBe(true);
  });
});
