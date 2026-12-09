// @vitest-environment node
// Every in-app link lands on a real page [7 Dec 2026]: the rail's
// Notifications opened /dashboard/notifications, which had no page, so the
// [username] profile route swallowed it ("@notifications: This profile isn't
// available"). Every literal /dashboard href, push and replace in src must
// resolve to a page under src/app, and a link whose first segment is a word
// must hit a static page, never the [username] profile; only an interpolated
// first segment (`/dashboard/${username}`) may open a profile.
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative, sep } from "node:path";
import { describe, expect, it } from "vitest";

const SRC = join(__dirname, "../..");
const APP = join(SRC, "app");

/** Route patterns from the page files: `/dashboard/orders/[id]`. */
function pages(dir = APP): string[][] {
  const out: string[][] = [];
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) {
      if (entry.name === "api") continue;
      out.push(...pages(path));
    } else if (/^page\.(tsx|ts|dev\.tsx)$/.test(entry.name)) {
      const segments = relative(APP, dir)
        .split(sep)
        .filter((s) => s && !/^\(.*\)$/.test(s));
      out.push(segments);
    }
  }
  return out;
}

function sources(dir: string): string[] {
  const out: string[] = [];
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) {
      if (!["generated", "mocks", "api"].includes(entry.name)) {
        out.push(...sources(path));
      }
    } else if (/\.tsx?$/.test(entry.name) && !/\.test\./.test(entry.name)) {
      out.push(path);
    }
  }
  return out;
}

const DYNAMIC = "\u0000";
/** Literal and template links to the app, with `${…}` as a dynamic segment. */
const LINK =
  /(?:href|push|replace|prefetch)\s*(?:=|:|\()\s*\{?\s*(["'`])(\/dashboard(?:\/[^"'`?#\s]*)?)(?:[?#][^"'`]*)?\1/g;

function linksIn(file: string): { path: string; where: string }[] {
  const text = readFileSync(file, "utf8");
  const out: { path: string; where: string }[] = [];
  for (const m of text.matchAll(LINK)) {
    const line = text.slice(0, m.index).split("\n").length;
    out.push({
      path: m[2]!.replace(/\$\{[^}]*\}/g, DYNAMIC),
      where: `${relative(SRC, file)}:${line}`,
    });
  }
  return out;
}

/** The page a path lands on, static segments first, as Next.js picks. */
function resolve(path: string, table: string[][]): string[] | null {
  const parts = path.split("/").filter(Boolean);
  const fits = (route: string[]) =>
    route.length === parts.length &&
    route.every((seg, i) => {
      const part = parts[i]!;
      if (seg.startsWith("[")) return true;
      return part === seg;
    });
  const candidates = table.filter(fits);
  // the most static route wins (Next.js route precedence)
  const score = (route: string[]) =>
    route.map((seg) => (seg.startsWith("[") ? "1" : "0")).join("");
  return candidates.sort((a, b) => score(a).localeCompare(score(b)))[0] ?? null;
}

describe("in-app links resolve to real pages", () => {
  const table = pages();
  const links = sources(SRC).flatMap(linksIn);

  it("reads the routes and the links", () => {
    expect(table.length).toBeGreaterThan(50);
    expect(links.length).toBeGreaterThan(80);
    expect(table.some((r) => r.join("/") === "dashboard/[username]")).toBe(
      true,
    );
  });

  it("every link lands on a page", () => {
    const missing = links
      .filter((l) => !resolve(l.path, table))
      .map((l) => `${l.where}: ${l.path.replace(/\u0000/g, "${…}")}`);
    expect(missing).toEqual([]);
  });

  it("a worded first segment never falls through to the [username] profile", () => {
    const swallowed = links
      .filter((l) => {
        const first = l.path.split("/")[2];
        if (!first || first === DYNAMIC) return false;
        const route = resolve(l.path, table);
        return route?.[1] === "[username]";
      })
      .map((l) => `${l.where}: ${l.path}`);
    expect(swallowed).toEqual([]);
  });

  it("the rail and the phone bars link only to pages", () => {
    const chrome = [
      "components/ui/NavRail.tsx",
      "components/dashboard/PhoneChrome.tsx",
    ];
    const chromeLinks = links.filter((l) =>
      chrome.some((c) => l.where.startsWith(c)),
    );
    expect(chromeLinks.map((l) => l.path)).toEqual(
      expect.arrayContaining([
        "/dashboard",
        "/dashboard/explore",
        "/dashboard/notifications",
        "/dashboard/orders",
        "/dashboard/measure",
        "/dashboard/settings",
      ]),
    );
    for (const l of chromeLinks) {
      const route = resolve(l.path, table);
      expect(route, l.where).not.toBeNull();
      expect(route?.[1], `${l.where}: ${l.path}`).not.toBe("[username]");
    }
  });

  it("the resolver falls through to the profile for an unknown word", () => {
    expect(resolve("/dashboard/notificationz", table)?.join("/")).toBe(
      "dashboard/[username]",
    );
    expect(resolve("/dashboard/orders", table)?.join("/")).toBe(
      "dashboard/orders",
    );
    expect(
      statSync(join(APP, "dashboard/notifications/page.tsx")).isFile(),
    ).toBe(true);
  });
});
