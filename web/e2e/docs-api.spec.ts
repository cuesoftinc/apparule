import { test, expect, type Page } from "@playwright/test";

/**
 * Public API reference (F0-8, APP-004) — /docs/api embeds the Scalar
 * interactive reference rendered from the repo's canonical OpenAPI
 * document, served at /docs/api/openapi.yaml. Public surface: no auth,
 * marketing nav chrome, reachable from the footer's Docs column.
 */

/**
 * Payload diet (2026-07-21): Scalar mounts on first user intent (pointer /
 * key / wheel / touch / scroll, or the explicit load button) — a mouse
 * nudge is the smallest trusted gesture. Every navigation needs re-arming,
 * and a gesture racing hydration is inert, so nudge until the placeholder's
 * Load affordance gives way to the mounting reference.
 */
async function armReference(page: Page) {
  await expect(async () => {
    await page.mouse.move(12, 12);
    await page.mouse.move(24, 24);
    await expect(
      page.getByRole("button", { name: "Load the interactive API reference" }),
    ).toHaveCount(0, { timeout: 1_000 });
  }).toPass({ timeout: 15_000 });
}
test.describe("API reference — /docs/api", () => {
  test("route 200s and Scalar renders operations from the spec", async ({
    page,
  }) => {
    const response = await page.goto("/docs/api");
    expect(response?.status()).toBe(200);

    // The landing's own bar is the header of the public docs surface, and the page has its h1.
    await expect(
      page.getByRole("link", { name: "Apparule, back to the top" }),
    ).toBeVisible();
    await expect(
      page.getByRole("link", { name: "Get the App" }).first(),
    ).toBeVisible();
    await expect(
      page.getByRole("heading", { name: "API reference", level: 1 }),
    ).toHaveCount(1);

    // Arm the payload gate (2026-07-21): Scalar mounts on the first user
    // gesture — a pointer move is the lightest real-visitor signal.
    // Scalar then hydrates client-side from /docs/api/openapi.yaml: the
    // spec title and a known operation summary (GET /api/v1/me) render.
    await armReference(page);
    await expect(
      page.getByRole("heading", { name: "Apparule API" }),
    ).toBeVisible({ timeout: 20_000 });
    await expect(
      page.getByText("Resolve caller's account").first(),
    ).toBeVisible();

    // Scalar's developer toolbar is author chrome — never on the public
    // reference (showDeveloperTools: "never"; the default leaks it on
    // localhost-class hosts, which is exactly how e2e runs).
    await expect(page.getByText("Developer Tools")).toHaveCount(0);
  });

  test("the reference mounts on its own once the page has settled, with no gesture", async ({
    page,
  }) => {
    await page.goto("/docs/api");
    // Before it has settled the placeholder reserves the embed's viewport slice and offers the explicit Load affordance.
    await expect(
      page.getByRole("button", { name: "Load the interactive API reference" }),
    ).toBeVisible();
    // A visitor who touches nothing still gets the reference.
    await expect(
      page.getByRole("heading", { name: "Apparule API" }),
    ).toBeVisible({ timeout: 20_000 });
  });

  test("payload gate: the explicit Load button serves the gesture-free path", async ({
    page,
  }) => {
    await page.goto("/docs/api");
    const load = page.getByRole("button", {
      name: "Load the interactive API reference",
    });
    await expect(load).toBeVisible();
    // SR virtual-cursor activation produces a click with no pointer or
    // key gesture — dispatch a bare click to walk that exact path (with
    // a toPass retry: a dispatch racing hydration is inert).
    await expect(async () => {
      if (await load.isVisible()) await load.dispatchEvent("click");
      await expect(
        page.getByRole("heading", { name: "Apparule API" }),
      ).toBeVisible({ timeout: 2_000 });
    }).toPass({ timeout: 20_000 });
  });

  test("the OpenAPI document is served at /docs/api/openapi.yaml", async ({
    request,
  }) => {
    const response = await request.get("/docs/api/openapi.yaml");
    expect(response.status()).toBe(200);
    const body = await response.text();
    expect(body).toContain("openapi: 3.1.0");
    expect(body).toContain("title: Apparule API");
  });
});
