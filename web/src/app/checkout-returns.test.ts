// @vitest-environment node
// Every address the API sends a customer back to after a hosted checkout
// (Stripe success_url / cancel_url, Paystack callback_url, Stripe Connect
// return_url) must be a real page of the web app [15 Dec 2026]: /ads/paid and
// /ads/cancelled showed "This page doesn't exist" because no page was there.
// The API builds these on the web origin (PublicWebURL, `web +`, `back :=`,
// `base +`); each literal path there must resolve to a page under src/app.
import { readdirSync, readFileSync } from "node:fs";
import { join, relative, sep } from "node:path";
import { describe, expect, it } from "vitest";

const APP = __dirname;
const SERVICE = join(__dirname, "../../../api/common/internal/service");

function pages(dir = APP): string[][] {
  const out: string[][] = [];
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) {
      if (entry.name !== "api") out.push(...pages(path));
    } else if (/^page\.(tsx|ts)$/.test(entry.name)) {
      out.push(
        relative(APP, dir)
          .split(sep)
          .filter((s) => s && !/^\(.*\)$/.test(s)),
      );
    }
  }
  return out;
}

/** The web paths the API's non-test Go source builds on the web origin. */
export function apiReturnPaths(): string[] {
  const found = new Set<string>();
  for (const file of readdirSync(SERVICE)) {
    if (!file.endsWith(".go") || file.endsWith("_test.go")) continue;
    for (const line of readFileSync(join(SERVICE, file), "utf8").split("\n")) {
      if (!/PublicWebURL|\bweb\s*\+|\bback\s*:?=|\bbase\s*\+/.test(line))
        continue;
      for (const m of line.matchAll(/"(\/[a-z][a-z0-9/_-]*)/g)) {
        found.add(m[1]!.replace(/\/$/, ""));
      }
    }
  }
  return [...found].sort();
}

function resolves(path: string, routes: string[][]): boolean {
  const parts = path.split("/").filter(Boolean);
  return routes.some(
    (r) =>
      r.length === parts.length &&
      r.every((seg, i) => /^\[.+\]$/.test(seg) || seg === parts[i]),
  );
}

describe("checkout return addresses", () => {
  const paths = apiReturnPaths();
  const routes = pages();

  it("finds the return addresses the API builds", () => {
    expect(paths).toEqual(
      expect.arrayContaining([
        "/ads/paid",
        "/ads/cancelled",
        "/orders/paid",
        "/orders/cancelled",
        "/dashboard/tickets",
        "/dashboard/settings/payout",
      ]),
    );
  });

  it.each(paths)("%s is a page of the web app", (path) => {
    expect(resolves(path, routes), `${path} has no page under src/app`).toBe(
      true,
    );
  });
});
