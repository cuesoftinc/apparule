// axe sweep of every dashboard route, Light, in TEST_MODE against
// the in-app mock: no serious or critical violation on any of them. One test
// walks every route and fails once with the whole list, so one run
// names every offender. A route added under src/app/dashboard fails the
// coverage test until it is listed here.
import { readdirSync, statSync } from "node:fs";
import path from "node:path";
import AxeBuilder from "@axe-core/playwright";
import { expect, test, type Page } from "@playwright/test";
import { holdMockStore } from "./store-lock";

holdMockStore();
test.describe.configure({ mode: "serial" });

const DASHBOARD_DIR = path.join(process.cwd(), "src", "app", "dashboard");

// Seeded ids of the mock store (src/mocks); a dynamic segment is written as
// the segment name (ID) or the whole pattern (SEEDED_ID) with its seeded value.
const ID: Record<string, string> = {
  "[username]": "kiki.adeyemi",
  "[slug]": "africa-fashion-week-nigeria",
  "[postId]": "post-1",
};
const SEEDED_ID: Record<string, string> = {
  "/dashboard/ads/[id]": "camp-ankara-suit",
  "/dashboard/events/[id]": "evt-ankara-night-market",
  "/dashboard/live/[id]": "live-zainab-runway",
  "/dashboard/live/go/[id]": "live-1",
  "/dashboard/messages/[id]": "conv-nneka",
  "/dashboard/orders/[id]": "req-apr-1042",
  "/dashboard/review/[id]": "post-review-1",
  "/dashboard/studio/clients/[id]": "CLIENT",
  "/dashboard/wholesale/orders/[id]": "ord-1",
  "/dashboard/wholesale/samples/[id]": "smp-1",
};

// Every page.tsx under src/app/dashboard, as a route pattern.
function routePatterns(dir = DASHBOARD_DIR, prefix = "/dashboard"): string[] {
  const found: string[] = [];
  for (const name of readdirSync(dir)) {
    const full = path.join(dir, name);
    if (statSync(full).isDirectory()) {
      found.push(...routePatterns(full, `${prefix}/${name}`));
    } else if (name === "page.tsx") {
      found.push(prefix);
    }
  }
  return found.sort();
}

// The pattern with each dynamic segment filled from the seeded store.
function concrete(pattern: string, clientId: string): string {
  let out = "";
  let walked = "";
  for (const segment of pattern.split("/").slice(1)) {
    walked += `/${segment}`;
    if (!segment.startsWith("[")) {
      out += `/${segment}`;
      continue;
    }
    const seeded = SEEDED_ID[walked];
    const value = seeded === "CLIENT" ? clientId : (seeded ?? ID[segment]);
    if (!value) throw new Error(`${pattern} has no seeded id for ${segment}`);
    out += `/${value}`;
  }
  return out;
}

async function signIn(page: Page, theme: "light" | "dark") {
  await page.addInitScript((mode) => {
    window.localStorage.setItem("apparule.theme", mode);
  }, theme);
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
}

// The first client of the signed-in designer's book, which the mock mints with
// a generated id; "x" opens the screen's not-found state when there is none.
async function firstClientId(page: Page): Promise<string> {
  const res = await page.request.get("/api/mock/v1/designer/clients");
  if (!res.ok()) return "x";
  const body = (await res.json()) as unknown;
  const list = Array.isArray(body)
    ? body
    : ((body as { data?: unknown[]; items?: unknown[] }).data ??
      (body as { items?: unknown[] }).items ??
      []);
  const first = list[0] as { id?: string } | undefined;
  return first?.id ?? "x";
}

test.use({ viewport: { width: 1440, height: 900 } });

test("every dashboard page.tsx is on the sweep, with a seeded id for each dynamic segment", () => {
  const patterns = routePatterns();
  expect(patterns.length, "no dashboard routes read").toBeGreaterThan(50);
  for (const pattern of patterns) {
    expect(concrete(pattern, "client-id")).not.toContain("[");
  }
});

for (const theme of ["light"] as const) {
  test(`${theme}: no serious or critical axe violation on any dashboard route`, async ({
    page,
    request,
  }) => {
    test.setTimeout(20 * 60_000);
    const reset = await request.post("/api/mock/v1/testing/reset");
    if (!reset.ok()) throw new Error("mock store reset failed");
    await signIn(page, theme);
    const clientId = await firstClientId(page);

    const patterns = routePatterns();
    const offenders: string[] = [];
    let swept = 0;
    for (const pattern of patterns) {
      const route = concrete(pattern, clientId);
      await page.goto(route);
      await expect(
        page.locator("main").first(),
        `${route} renders`,
      ).toBeVisible();
      // Let the screen's own data settle: loading skeletons are not the page.
      await page.waitForLoadState("networkidle");
      const results = await new AxeBuilder({ page })
        // label-in-name (WCAG 2.5.3) is not swept yet.
        .disableRules(["label-content-name-mismatch"])
        .analyze();
      swept += 1;
      for (const v of results.violations) {
        if (v.impact === "serious" || v.impact === "critical") {
          offenders.push(
            `${theme} ${route} ${v.impact} ${v.id} x${v.nodes.length}`,
          );
        }
      }
    }
    expect(swept, "the sweep read no routes").toBe(patterns.length);
    expect(offenders, offenders.join("\n")).toEqual([]);
  });
}
