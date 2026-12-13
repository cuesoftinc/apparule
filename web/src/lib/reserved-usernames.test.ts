import { readdirSync } from "node:fs";
import path from "node:path";
import { describe, expect, it } from "vitest";
import { isReservedUsername, RESERVED_USERNAMES } from "./reserved-usernames";

const USERNAME_RE = /^[a-z0-9._]{3,30}$/;
const APP = path.join(__dirname, "..", "app");
const DASHBOARD = path.join(APP, "dashboard");
const PUBLIC = path.join(__dirname, "..", "..", "public");
// Next's files that add no address of their own.
const NOT_ROUTES =
  /^(page|layout|error|not-found|loading|template|default|global-error)\.tsx?$|\.test\.|\.css$/;
// Metadata routes served under another name.
const SERVED_AS: Record<string, string> = {
  "robots.ts": "robots.txt",
  "sitemap.ts": "sitemap.xml",
  "manifest.ts": "manifest.webmanifest",
};

describe("reserved usernames", () => {
  it("covers every app page a username could shadow under /dashboard", () => {
    const pages = readdirSync(DASHBOARD, { withFileTypes: true })
      .filter((e) => e.isDirectory() && USERNAME_RE.test(e.name))
      .map((e) => e.name);
    expect(pages.length).toBeGreaterThan(10);
    expect(pages.filter((p) => !isReservedUsername(p))).toEqual([]);
  });

  it("covers every route and file at the site root a /{username} address could shadow", () => {
    const app = readdirSync(APP, { withFileTypes: true }).flatMap((e) => {
      if (e.isDirectory()) return /^[[(]/.test(e.name) ? [] : [e.name];
      if (NOT_ROUTES.test(e.name)) return [];
      return [SERVED_AS[e.name] ?? e.name];
    });
    const files = readdirSync(PUBLIC, { withFileTypes: true })
      .filter((e) => e.isFile())
      .map((e) => e.name);
    const names = [...app, ...files, "_next"].filter((n) =>
      USERNAME_RE.test(n),
    );
    expect(names).toEqual(
      expect.arrayContaining(["dashboard", "docs", "signin", "robots.txt"]),
    );
    expect(names.filter((n) => !isReservedUsername(n))).toEqual([]);
  });

  it("covers the /dashboard links the shell opens without a page folder", () => {
    expect(isReservedUsername("notifications")).toBe(true);
  });

  it("matches whatever case is typed", () => {
    expect(isReservedUsername("Settings")).toBe(true);
    expect(isReservedUsername("kiki.studio")).toBe(false);
  });

  it("names only valid usernames, once each", () => {
    expect(RESERVED_USERNAMES.every((n) => USERNAME_RE.test(n))).toBe(true);
    expect(new Set(RESERVED_USERNAMES).size).toBe(RESERVED_USERNAMES.length);
  });
});
