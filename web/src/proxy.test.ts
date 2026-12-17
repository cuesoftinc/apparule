// @vitest-environment node
import { readdirSync } from "node:fs";
import { join } from "node:path";
import { NextRequest } from "next/server";
import { afterEach, describe, expect, it, vi } from "vitest";
import { proxy } from "./proxy";

afterEach(() => vi.unstubAllEnvs());

const ask = (host: string, path = "/") =>
  proxy(
    new NextRequest(`http://internal:8080${path}`, {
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

  it("never routes a file of web/public through the proxy (App Hosting serves those without the server; routing them 404s them)", async () => {
    const { config } = await import("./proxy");
    const re = new RegExp(`^${config.matcher[0]}$`);
    const walk = (dir: string): string[] =>
      readdirSync(dir, { withFileTypes: true }).flatMap((e) =>
        e.isDirectory() ? walk(join(dir, e.name)) : [join(dir, e.name)],
      );
    const root = join(__dirname, "..", "public");
    const files = walk(root).map((f) =>
      f.slice(root.length).replaceAll("\\", "/"),
    );
    expect(files.length).toBeGreaterThan(50);
    expect(files.filter((f) => re.test(f))).toEqual([]);
  });

  it("marks the open-source edition's profiles, looks, Reels and events noindex on every host, and its marketing pages not", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    for (const path of ["/u/ada", "/p/abc", "/reels/abc", "/e/abc"])
      expect(ask("apparule.cuesoft.io", path).headers.get("x-robots-tag")).toBe(
        "noindex, nofollow",
      );
    for (const path of ["/", "/support", "/docs/api"])
      expect(
        ask("apparule.cuesoft.io", path).headers.get("x-robots-tag"),
      ).toBeNull();
    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    expect(
      ask("apparule.com", "/u/ada").headers.get("x-robots-tag"),
    ).toBeNull();
  });
});
