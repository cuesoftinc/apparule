// @vitest-environment node
// The phone tab bar shows only on the five tab roots [13 Dec 2026]: every
// dashboard page must be classified, and only the roots may show the bar.
import { readdirSync, readFileSync } from "node:fs";
import { join, relative, sep } from "node:path";
import { describe, expect, it } from "vitest";
import { DASHBOARD_PAGE_CHROME, isPhoneTabRoot } from "./phone-tab-roots";

const APP = join(__dirname, "../../app");

function pagePatterns(dir = join(APP, "dashboard")): string[] {
  const out: string[] = [];
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) {
      out.push(...pagePatterns(path));
    } else if (/^page\.(tsx|ts)$/.test(entry.name)) {
      const segments = relative(APP, dir)
        .split(sep)
        .filter((s) => s && !/^\(.*\)$/.test(s));
      out.push(`/${segments.join("/")}`);
    }
  }
  return out;
}

describe("phone tab bar roots", () => {
  it("classifies every dashboard page, and nothing that is not one", () => {
    const pages = pagePatterns().sort();
    expect(pages.length).toBeGreaterThan(50);
    expect(pages).toEqual(Object.keys(DASHBOARD_PAGE_CHROME).sort());
  });

  it("has exactly the five tab roots", () => {
    const roots = Object.entries(DASHBOARD_PAGE_CHROME)
      .filter(([, chrome]) => chrome !== "internal")
      .map(([pattern]) => pattern)
      .sort();
    expect(roots).toEqual(
      [
        "/dashboard",
        "/dashboard/explore",
        "/dashboard/discover",
        "/dashboard/measure",
        "/dashboard/reels",
        "/dashboard/profile",
        "/dashboard/[username]",
      ].sort(),
    );
  });

  it("shows the bar on the roots and your own profile only", () => {
    for (const root of [
      "/dashboard",
      "/dashboard/explore",
      "/dashboard/measure",
      "/dashboard/reels",
      "/dashboard/ada",
      "/dashboard/ada/",
    ]) {
      expect(isPhoneTabRoot(root, "ada"), root).toBe(true);
    }
    for (const internal of [
      "/dashboard/bola",
      "/dashboard/settings",
      "/dashboard/settings/privacy",
      "/dashboard/orders",
      "/dashboard/orders/o1",
      "/dashboard/messages",
      "/dashboard/messages/c1",
      "/dashboard/notifications",
      "/dashboard/vault",
      "/dashboard/try-on/p1",
      "/dashboard/events/e1",
      "/dashboard/create",
      "/dashboard/studio",
    ]) {
      expect(isPhoneTabRoot(internal, "ada"), internal).toBe(false);
    }
    // Before the account is read, no profile is a root.
    expect(isPhoneTabRoot("/dashboard/ada", null)).toBe(false);
  });

  it("the shell draws the phone bar only through the root check", () => {
    const shell = readFileSync(join(__dirname, "DashboardShell.tsx"), "utf8");
    expect(shell).toMatch(/isPhoneTabRoot\(/);
    expect(shell).toMatch(/phoneBar \? \(\s*<TabBar/);
  });
});
