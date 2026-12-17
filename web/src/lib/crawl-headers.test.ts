// @vitest-environment node
import { readdirSync } from "node:fs";
import { join } from "node:path";
import { afterEach, describe, expect, it, vi } from "vitest";
import config, { crawlHeaderRules } from "../../next.config";

afterEach(() => vi.unstubAllEnvs());

/** What Next does with a rule's `has` header and `source` for one request. */
function matches(
  rule: ReturnType<typeof crawlHeaderRules>[number],
  path: string,
  forwardedHost?: string,
): boolean {
  const source = new RegExp(
    `^${rule.source.replace(/:kind\(([^)]*)\)\/:path\*/, "($1)/.*").replace(/^\//, "/")}$`,
  );
  if (!source.test(path)) return false;
  for (const has of rule.has ?? []) {
    if (forwardedHost === undefined) return false;
    if (!new RegExp(`^${has.value}$`).test(forwardedHost)) return false;
  }
  return true;
}

const noindexFor = (path: string, host?: string): boolean =>
  crawlHeaderRules().some(
    (r) =>
      matches(r, path, host) && r.headers.some((h) => h.key === "X-Robots-Tag"),
  );

describe("crawl headers (from the config, not a proxy)", () => {
  it("are part of the config's headers", async () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    const rules = await (
      config("phase-production-build") as {
        headers: () => Promise<{ headers: { key: string }[] }[]>;
      }
    ).headers();
    expect(
      rules.some((r) => r.headers.some((h) => h.key === "X-Robots-Tag")),
    ).toBe(true);
  });

  it("send noindex on any host but the deployment's own, and nothing when the host is its own or unknown", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    for (const host of ["staging.apparule.com", "evil.test", "localhost:3000"])
      expect(noindexFor("/support", host), host).toBe(true);
    for (const host of [
      "apparule.com",
      "apparule.com:443",
      "apparule.com, proxy.internal",
      undefined,
    ])
      expect(noindexFor("/support", host), String(host)).toBe(false);
  });

  it("keep a foreign host's answer out of shared caches, and leave the framework's files and the cards alone", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    const [rule] = crawlHeaderRules();
    expect(rule.headers).toContainEqual({
      key: "Cache-Control",
      value: "private, no-store",
    });
    expect(matches(rule, "/_next/static/a.js", "evil.test")).toBe(false);
    expect(matches(rule, "/og/p/abc", "evil.test")).toBe(false);
  });

  it("never match a file of web/public, whose hashed copies are cached a year as immutable", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    const walk = (dir: string): string[] =>
      readdirSync(dir, { withFileTypes: true }).flatMap((e) =>
        e.isDirectory() ? walk(join(dir, e.name)) : [join(dir, e.name)],
      );
    const root = join(__dirname, "..", "..", "public");
    // The icons that live beside the pages are files too.
    const files = [
      ...walk(root).map((f) => f.slice(root.length)),
      "/favicon.ico",
      "/icon.svg",
      "/apple-icon.png",
    ];
    expect(files.length).toBeGreaterThan(50);
    expect(
      files.filter((f) => matches(crawlHeaderRules()[0], f, "evil.test")),
    ).toEqual([]);
    expect(crawlHeaderRules()[0].headers).toContainEqual({
      key: "Vary",
      value: "X-Forwarded-Host",
    });
  });

  it("still cover a dotted name on every route that takes a username, and any other dotted page path", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    for (const path of [
      "/u/ada.eze",
      "/press/the.outlet",
      "/stories/ada.eze",
      "/ada.eze",
      "/dashboard/profile/ada.eze",
      "/dashboard/designers/kemi.asoebi",
      "/p/x.y",
      "/reels/x.jpg.html",
      "/reels/some.reel",
    ])
      expect(noindexFor(path, "staging.example.test"), path).toBe(true);
  });

  it("mark the open-source edition's profiles, looks, Reels, events and cards noindex on its own host, and its marketing pages not", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    for (const path of [
      "/u/ada.eze",
      "/p/abc",
      "/reels/abc",
      "/e/abc",
      "/og/u/ada",
    ])
      expect(noindexFor(path, "apparule.cuesoft.io"), path).toBe(true);
    for (const path of ["/", "/support", "/docs/api"])
      expect(noindexFor(path, "apparule.cuesoft.io"), path).toBe(false);
    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    expect(noindexFor("/u/ada", "apparule.com")).toBe(false);
  });
});
