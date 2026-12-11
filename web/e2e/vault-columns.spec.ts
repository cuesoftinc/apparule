// The vault's 3D Body column is designed for the width [7 Dec 2026]: from
// 900, where the two columns stand side by side, the 3D preview card spans
// its column like the summary card above it (no narrower card with a ragged
// right edge); at 744 to 899, where the columns stack, the card keeps its
// drawing's width and the Height, Shoulder and Trouser Length figures stand
// beside it rather than a 353 px card floating in a wide row. The loading
// frame draws the card where the loaded card sits.
import { expect, test, type Page } from "@playwright/test";
import { answerPhotoConsent } from "./photo-consent";

async function signIn(page: Page) {
  await answerPhotoConsent(page);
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

// The two columns start on one line and keep one edge (7 Dec 2026 review:
// the summary card sat 8 px above the 1 Field to Verify banner under titles
// that line up, and the Height, Shoulder and Trouser Length figures started
// 4 px in from the card edge).
const readEdges = (page: Page) =>
  page.evaluate(() => {
    const box = (el: Element | null) => el?.getBoundingClientRect() ?? null;
    const panel = document.querySelector('[data-testid="body-panel"]')!;
    const figures = panel.querySelector("[data-preview-row]")!.children[1]!;
    const firstText = [...figures.querySelectorAll("span")].find(
      (s) => s.getBoundingClientRect().width > 0,
    )!;
    return {
      summary: box(panel.querySelector("[data-summary-card]"))!.toJSON(),
      banner: box(
        document.querySelector('[data-testid="confidence-summary"]'),
      )?.toJSON(),
      figures: box(firstText)!.toJSON(),
      previewLeft: box(panel.querySelector("[data-preview-row]")!.children[0]!)!
        .left,
    };
  });

for (const width of [1440, 1280, 1024, 900]) {
  test(`${width} the vault columns start on one line and keep one edge`, async ({
    page,
  }) => {
    await page.setViewportSize({ width, height: 900 });
    await signIn(page);
    await page.goto("/dashboard/vault");
    await expect(page.getByTestId("confidence-summary")).toBeVisible();
    const r = await readEdges(page);
    expect(Math.abs(r.summary.top - r.banner!.top)).toBeLessThanOrEqual(1);
    expect(Math.abs(r.figures.left - r.summary.left)).toBeLessThanOrEqual(1);
  });
}

// The loading frame mirrors the loaded one (7 Dec 2026 review: an empty
// outlined box for the summary card, rows on a 44 px pitch with no rules
// against the loaded 47 px).
const readFrame = (page: Page, root: string) =>
  page.evaluate((sel) => {
    const scope = document.querySelector(sel)!;
    const card = scope.querySelector("[data-summary-card]")!;
    const rows = [
      ...scope.querySelectorAll(
        '[data-testid^="measure-row-"], [data-skeleton-row]',
      ),
    ].map((el) => (el.closest("li") ?? el) as HTMLElement);
    const tops = rows.slice(0, 4).map((r) => r.getBoundingClientRect().top);
    return {
      cardHeight: card.getBoundingClientRect().height,
      cardParts: [...card.querySelectorAll("*")].filter((el) => {
        const r = el.getBoundingClientRect();
        return r.width > 0 && r.height > 0 && el.children.length === 0;
      }).length,
      pitch: tops.length > 1 ? tops[1]! - tops[0]! : 0,
      ruled:
        rows.length > 0 &&
        rows.every((r) => getComputedStyle(r).borderBottomWidth === "1px"),
      bannerHeight:
        scope
          .querySelector(
            '[data-testid="confidence-summary"], [data-skeleton-banner]',
          )
          ?.getBoundingClientRect().height ?? 0,
    };
  }, root);

function frameFaults(
  loaded: Awaited<ReturnType<typeof readFrame>>,
  loading: Awaited<ReturnType<typeof readFrame>>,
): string[] {
  const out: string[] = [];
  if (Math.abs(loading.cardHeight - loaded.cardHeight) > 1)
    out.push(
      `the summary card is ${loading.cardHeight - loaded.cardHeight} px off`,
    );
  if (loading.cardParts < 3) out.push("the summary card is an empty box");
  if (Math.abs(loading.pitch - loaded.pitch) > 1)
    out.push(`rows on a ${loading.pitch} px pitch, loaded ${loaded.pitch}`);
  if (!loading.ruled) out.push("the loading rows have no rules");
  if (Math.abs(loading.bannerHeight - loaded.bannerHeight) > 2)
    out.push(
      `the banner is ${loading.bannerHeight - loaded.bannerHeight} px off`,
    );
  return out;
}

for (const width of [1440, 1024, 834, 744]) {
  test(`${width} the vault loading frame mirrors the loaded rows and card`, async ({
    page,
  }) => {
    await page.setViewportSize({ width, height: 900 });
    await signIn(page);
    await page.goto("/dashboard/vault");
    await expect(page.getByTestId("confidence-summary")).toBeVisible();
    const loaded = await readFrame(page, "main");
    await page.route(
      "**/api/mock/v1/me/sessions*",
      () => new Promise(() => {}),
    );
    await page.reload();
    await expect(page.getByTestId("vault-loading")).toBeVisible();
    const loading = await readFrame(page, '[data-testid="vault-loading"]');
    expect(frameFaults(loaded, loading)).toEqual([]);
  });
}

test("the frame check fails an empty card and a tight unruled list", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await signIn(page);
  await page.goto("/dashboard/vault");
  await expect(page.getByTestId("confidence-summary")).toBeVisible();
  const loaded = await readFrame(page, "main");
  await page.route("**/api/mock/v1/me/sessions*", () => new Promise(() => {}));
  await page.reload();
  await expect(page.getByTestId("vault-loading")).toBeVisible();
  await page.addStyleTag({
    content:
      "[data-testid=vault-loading] [data-summary-card] > *{display:none!important}[data-skeleton-row]{height:44px!important;border-bottom-width:0!important}",
  });
  const found = frameFaults(
    loaded,
    await readFrame(page, '[data-testid="vault-loading"]'),
  ).join("\n");
  expect(found).toContain("empty box");
  expect(found).toContain("pitch");
  expect(found).toContain("no rules");
});

// The empty line reads on one line from 744 and never strands a word on a
// phone (7 Dec 2026 review: "scan" alone on a second line in a 1200 px area).
const emptyLines = (page: Page) =>
  page.evaluate(() => {
    const p = document.querySelector('[data-context="vault"] p')!;
    const range = document.createRange();
    const words: { top: number }[] = [];
    const text = p.firstChild!;
    const content = text.textContent ?? "";
    let at = 0;
    for (const word of content.split(" ")) {
      const start = content.indexOf(word, at);
      range.setStart(text, start);
      range.setEnd(text, start + word.length);
      words.push({ top: Math.round(range.getBoundingClientRect().top) });
      at = start + word.length;
    }
    const tops = [...new Set(words.map((w) => w.top))];
    const last = words.filter((w) => w.top === tops[tops.length - 1]).length;
    return { lines: tops.length, lastLineWords: last };
  });

for (const width of [1440, 1024, 834, 744, 393]) {
  test(`${width} the vault empty line is laid out for the width`, async ({
    page,
  }) => {
    await page.setViewportSize({ width, height: 900 });
    await signIn(page);
    await page.route("**/api/mock/v1/me/sessions*", (r) =>
      r.fulfill({ json: { items: [], next_cursor: null } }),
    );
    await page.goto("/dashboard/vault");
    await expect(page.locator('[data-context="vault"]')).toBeVisible();
    const r = await emptyLines(page);
    if (width >= 744) expect(r.lines).toBe(1);
    else expect(r.lastLineWords).toBeGreaterThan(1);
  });
}

// A dialog's scrim covers the rail too: with every element made hittable,
// the point in the middle of the rail lands on the scrim, not the rail.
async function railCovered(page: Page) {
  await page.addStyleTag({ content: "*{pointer-events:auto!important}" });
  return page.evaluate(() => {
    const rail = document.querySelector("nav")!.getBoundingClientRect();
    const top = document.elementFromPoint(
      rail.left + rail.width / 2,
      rail.top + rail.height / 2,
    )!;
    return !top.closest("nav") && getComputedStyle(top).position === "fixed";
  });
}

for (const width of [1280, 744]) {
  test(`${width} the vault dialogs dim the rail with the page`, async ({
    page,
  }) => {
    await page.setViewportSize({ width, height: 900 });
    await signIn(page);
    await page.goto("/dashboard/vault");
    await page.getByTestId("vault-retake").click();
    await expect(page.getByTestId("capture-options-dialog")).toBeVisible();
    expect(await railCovered(page)).toBe(true);
    // the scrim of 7 Dec, at z-30 under the rail's z-40 column
    await page.evaluate(() => {
      const rail = document.querySelector("nav")!.getBoundingClientRect();
      const scrim = document.elementFromPoint(
        rail.left + rail.width / 2,
        rail.top + rail.height / 2,
      ) as HTMLElement;
      scrim.style.zIndex = "30";
    });
    expect(await railCovered(page)).toBe(false);
  });
}

// The Your Measurements column keeps one left edge [8 Dec 2026]: its title,
// the template pill, every row name and the Download My Data link starts on it; the 3D Body column's action row starts on the content edge (no 4, 12 or 16 px of padding in); the page
// header's Help ends on the content's right edge; every measurement row is
// drawn in the page's own scroll (no inner box hiding rows).
for (const width of [1440, 1024, 834, 744]) {
  test(`${width} the measurements column keeps one edge and shows every row`, async ({
    page,
  }) => {
    await page.setViewportSize({ width, height: 900 });
    await signIn(page);
    await page.goto("/dashboard/vault");
    await expect(page.getByTestId("measurements-panel")).toBeVisible();
    await expect(page.getByTestId("vault-share")).toBeVisible();
    const r = await page.evaluate(() => {
      const textLeft = (el: Element | null) => {
        if (!el) return null;
        const range = document.createRange();
        range.selectNodeContents(el);
        return range.getBoundingClientRect().left;
      };
      const textRight = (el: Element | null) => {
        if (!el) return null;
        const range = document.createRange();
        range.selectNodeContents(el);
        return range.getBoundingClientRect().right;
      };
      const panel = document.querySelector(
        '[data-testid="measurements-panel"]',
      )!;
      const rows = [...panel.querySelectorAll('[data-testid^="measure-row-"]')];
      const download = [...panel.querySelectorAll("a")].find(
        (a) => a.textContent?.trim() === "Download My Data",
      );
      const content = document
        .querySelector("[data-page-content]")!
        .getBoundingClientRect();
      const help = [...document.querySelectorAll("[data-page-header] a")].find(
        (a) => a.textContent?.trim() === "Help",
      );
      const grid = panel.querySelector('[data-testid="vault-grid"]')!;
      return {
        title: textLeft(panel.querySelector("h2")),
        names: rows.map((row) => textLeft(row.querySelector("span"))),
        download: textLeft(download ?? null),
        // Retake leads the 3D Body column's one action row (Share Measurements beside it, Copy Measurements in its More menu): the row starts on that column's edge, the content's left edge
        share:
          document
            .querySelector('[data-testid="vault-retake"]')
            ?.getBoundingClientRect().left ?? null,
        help: textRight(help ?? null),
        left: content.left,
        right: content.right,
        clipped: grid.scrollHeight - grid.clientHeight,
      };
    });
    const out: string[] = [];
    const edge = r.title!;
    const off = (label: string, x: number | null) => {
      if (x === null || Math.abs(x - edge) > 1)
        out.push(
          `${label} starts ${x === null ? "nowhere" : Math.round(x - edge)} px off the column edge`,
        );
    };
    r.names.forEach((x, i) => off(`row ${i + 1}`, x));
    off("Download My Data", r.download);
    if (r.share === null || Math.abs(r.share - r.left) > 1)
      out.push(
        `the action row starts ${r.share === null ? "nowhere" : Math.round(r.share - r.left)} px off the content edge`,
      );
    if (r.names.length === 0) out.push("no measurement rows read");
    if (r.help === null || Math.abs(r.help - r.right) > 1)
      out.push(
        `Help ends ${r.help === null ? "nowhere" : Math.round(r.right - r.help)} px short of the right edge`,
      );
    if (r.clipped > 0)
      out.push(`${r.clipped} px of rows hidden in an inner scroll`);
    expect(out).toEqual([]);
  });
}
