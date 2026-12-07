// The vault's 3D Body column is designed for the width [7 Dec 2026]: from
// 900, where the two columns stand side by side, the 3D preview card spans
// its column like the summary card above it (no narrower card with a ragged
// right edge); at 744 to 899, where the columns stack, the card keeps its
// drawing's width and the Height, Shoulder and Trouser Length figures stand
// beside it rather than a 353 px card floating in a wide row. The loading
// frame draws the card where the loaded card sits.
import { expect, test, type Page } from "@playwright/test";

async function signIn(page: Page) {
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
}

interface Reading {
  summary: DOMRect;
  card: DOMRect;
  figures: DOMRect;
}

const read = (page: Page, root: string) =>
  page.evaluate((sel): Reading => {
    const panel = document.querySelector(sel)!;
    const box = (el: Element | null | undefined) =>
      el ? el.getBoundingClientRect().toJSON() : null;
    const row = panel.querySelector("[data-preview-row]")!;
    return {
      summary: box(panel.querySelector("[data-summary-card]")),
      card: box(row.children[0]),
      figures: box(row.children[1]),
    } as Reading;
  }, root);

function faults(width: number, r: Reading): string[] {
  const out: string[] = [];
  if (width >= 900) {
    if (Math.abs(r.card.right - r.summary.right) > 1)
      out.push(
        `the preview card ends ${r.summary.right - r.card.right} px short of the summary card`,
      );
    if (r.figures.top < r.card.bottom)
      out.push("the figures do not sit under the card");
  } else {
    if (r.figures.left < r.card.right + 24)
      out.push("the figures do not stand beside the card");
    if (Math.abs(r.figures.right - r.summary.right) > 1)
      out.push("the figures do not reach the column edge");
  }
  return out;
}

for (const width of [1440, 1280, 1024, 900, 834, 744]) {
  test(`${width} the 3D Body column is laid out for the width`, async ({
    page,
  }) => {
    await page.setViewportSize({ width, height: 900 });
    await signIn(page);
    await page.goto("/dashboard/vault");
    await expect(page.getByTestId("body-panel")).toBeVisible();
    const loaded = await read(page, '[data-testid="body-panel"]');
    expect(faults(width, loaded)).toEqual([]);

    // The loading frame draws the card where the loaded card sits.
    await page.route(
      "**/api/mock/v1/me/sessions*",
      () => new Promise(() => {}),
    );
    await page.reload();
    await expect(page.getByTestId("vault-loading")).toBeVisible();
    const loading = await read(page, '[data-testid="vault-loading"]');
    expect(Math.abs(loading.card.left - loaded.card.left)).toBeLessThan(2);
    expect(Math.abs(loading.card.width - loaded.card.width)).toBeLessThan(2);
    expect(
      Math.abs(loading.summary.height - loaded.summary.height),
    ).toBeLessThan(3);
  });
}

test("the check fails a fixed narrow card at 1440", async ({ page }) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await signIn(page);
  await page.goto("/dashboard/vault");
  await expect(page.getByTestId("body-panel")).toBeVisible();
  await page.addStyleTag({
    content: "[data-preview-row] > :first-child{width:353px!important}",
  });
  await page.waitForTimeout(200);
  const found = faults(1440, await read(page, '[data-testid="body-panel"]'));
  expect(found.join("\n")).toContain("short of the summary card");
});
