import { readdirSync } from "node:fs";
import path from "node:path";
import { describe, expect, it } from "vitest";
import { isReservedUsername, RESERVED_USERNAMES } from "./reserved-usernames";

const USERNAME_RE = /^[a-z0-9._]{3,30}$/;
const DASHBOARD = path.join(__dirname, "..", "app", "dashboard");

describe("reserved usernames", () => {
  it("covers every app page a username could shadow under /dashboard", () => {
    const pages = readdirSync(DASHBOARD, { withFileTypes: true })
      .filter((e) => e.isDirectory() && USERNAME_RE.test(e.name))
      .map((e) => e.name);
    expect(pages.length).toBeGreaterThan(10);
    expect(pages.filter((p) => !isReservedUsername(p))).toEqual([]);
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
