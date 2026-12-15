// A visitor with no session opens a shared post: nothing asks who they are except the quiet probe (an empty 204), so the console shows no failed request.
import { expect, test } from "@playwright/test";
import { holdMockStore } from "./store-lock";

holdMockStore();

test("/p/{id} signed out asks /me only as a probe", async ({ page }) => {
  const asked: { probe: boolean }[] = [];
  const errors: string[] = [];
  page.on("request", (r) => {
    if (
      /\/v1\/me(\?|$)/.test(new URL(r.url()).pathname + new URL(r.url()).search)
    )
      asked.push({ probe: r.headers()["x-session-probe"] === "1" });
  });
  page.on("console", (m) => {
    if (m.type() === "error") errors.push(m.text());
  });
  await page.goto("/p/post-print-couple");
  await expect(page.getByRole("main")).toBeVisible();
  await page.waitForLoadState("networkidle");
  expect(asked.length).toBeGreaterThan(0);
  expect(asked.every((a) => a.probe)).toBe(true);
  expect(errors.filter((e) => /401|\/me/.test(e))).toEqual([]);
});
