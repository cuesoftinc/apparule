// The public child safety standards page (Google Play Child Safety Standards):
// it answers signed out, never side-scrolls or leaves a word alone on a last
// line in Light or Dark, and its On This Page links land on their sections
// below the sticky nav. Runs in TEST_MODE.
import { expect, test, type Page } from "@playwright/test";

const PATH = "/child-safety";
const SECTIONS = [
  "our-standards",
  "who-can-use-apparule",
  "how-to-report",
  "what-we-do-with-reports",
  "contact",
];

const THEMES = ["light", "dark"] as const;
const WIDTHS = [360, 390, 744, 834, 1280];

async function open(page: Page, width: number, theme: (typeof THEMES)[number]) {
  await page.emulateMedia({ colorScheme: theme });
  await page.addInitScript((value) => {
    try {
      localStorage.setItem("apparule.theme", value);
    } catch {
      // storage blocked: the colour scheme still applies
    }
  }, theme);
  await page.setViewportSize({ width, height: 900 });
  await page.goto(PATH);
  await expect(page.locator("main")).toBeVisible();
  await page.evaluate(() => document.fonts.ready);
}

// Every text block of main whose text wraps: the words on its last line.
// Returns the blocks whose last line holds one word.
function loneWords() {
  const blocks = [
    ...document.querySelectorAll<HTMLElement>(
      "main :is(h1, h2, h3, p, span, a, li)",
    ),
  ].filter((el) =>
    [...el.childNodes].some(
      (n) => n.nodeType === Node.TEXT_NODE && (n.textContent ?? "").trim(),
    ),
  );
  const lone: string[] = [];
  let wrapped = 0;
  for (const el of blocks) {
    const tops: number[] = [];
    for (const node of el.childNodes) {
      if (node.nodeType !== Node.TEXT_NODE) continue;
      const text = node.textContent ?? "";
      for (const match of text.matchAll(/\S+/g)) {
        const range = document.createRange();
        range.setStart(node, match.index ?? 0);
        range.setEnd(node, (match.index ?? 0) + match[0].length);
        const rect = range.getClientRects()[0];
        if (rect && rect.width > 0) tops.push(Math.round(rect.top));
      }
    }
    const last = Math.max(...tops);
    const lines = new Set(tops).size;
    if (lines < 2) continue;
    wrapped += 1;
    if (tops.filter((top) => Math.abs(top - last) <= 2).length === 1)
      lone.push(el.textContent?.trim() ?? "");
  }
  return { blocks: blocks.length, wrapped, lone };
}

test.describe("Child safety standards", () => {
  test("answers 200 signed out", async ({ page }) => {
    const response = await page.goto(PATH);
    expect(response?.status()).toBe(200);
    await expect(
      page.getByRole("heading", {
        level: 1,
        name: "Apparule Child Safety Standards",
      }),
    ).toBeVisible();
    await expect(page.locator("main")).toContainText("CSAE");
  });

  for (const theme of THEMES)
    for (const width of WIDTHS) {
      test(`${theme} ${width}: no overflow and no lone last word`, async ({
        page,
      }) => {
        await open(page, width, theme);
        expect(
          await page.evaluate(() => document.documentElement.dataset.theme),
        ).toBe(theme);
        const overflow = await page.evaluate(
          () =>
            document.documentElement.scrollWidth -
            document.documentElement.clientWidth,
        );
        expect(overflow).toBeLessThanOrEqual(0);
        const wrap = await page.evaluate(loneWords);
        console.log(
          `${theme} ${width}: ${wrap.blocks} text blocks, ${wrap.wrapped} wrapped, ${wrap.lone.length} lone last words`,
        );
        expect(wrap.blocks).toBeGreaterThan(80);
        expect(wrap.wrapped).toBeGreaterThan(10);
        expect(wrap.lone).toEqual([]);
      });
    }

  test("On This Page links scroll each section below the nav", async ({
    page,
  }) => {
    await page.setViewportSize({ width: 390, height: 844 });
    await page.goto(PATH);
    const contents = page.getByRole("navigation", { name: "On This Page" });
    for (const id of SECTIONS) {
      await contents.locator(`a[href="#${id}"]`).click();
      await expect(page).toHaveURL(new RegExp(`#${id}$`));
      await expect
        .poll(() =>
          page.evaluate((sectionId) => {
            const top = document
              .getElementById(sectionId)
              ?.getBoundingClientRect().top;
            const nav = document
              .querySelector('nav[aria-label="Home"]')
              ?.getBoundingClientRect().height;
            if (top === undefined || nav === undefined)
              return Number.POSITIVE_INFINITY;
            const atBottom =
              window.scrollY + window.innerHeight >=
              document.documentElement.scrollHeight - 1;
            return atBottom && top >= nav - 2 ? 0 : Math.abs(top - nav);
          }, id),
        )
        .toBeLessThanOrEqual(2);
      await page.evaluate(() => window.scrollTo(0, 0));
    }
  });
});
