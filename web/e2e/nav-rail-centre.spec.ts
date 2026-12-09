// The rail holds still [7 Dec 2026]: "why does the rail content jump up a bit
// on hover, and isn't it supposed to be in the center like this when
// collapsed". As on Instagram the logo sits at the top, the nav group is
// centred on the window (C87), and the footer sits at the
// bottom; opening the rail (72 to 244) moves no icon and not the mark, at
// every rail width and with Reduce Motion. Escape closes the panel and a
// pointer still over the rail does not reopen it until it leaves.
import { expect, test, type Page } from "@playwright/test";

const WIDTHS = [744, 1024, 1440] as const;
const TOL = 0.5;

interface Box {
  name: string;
  x: number;
  y: number;
  width: number;
  height: number;
}

async function signIn(page: Page) {
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
}

const rail = (page: Page) => page.locator("nav[data-hover-expand]");

/** The mark and every icon of the rail, by its accessible name. */
const boxes = (page: Page) =>
  rail(page).evaluate((nav) => {
    const out: Box[] = [];
    const mark = nav.querySelector('[data-testid="rail-mark"]');
    if (mark) {
      const r = mark.getBoundingClientRect();
      out.push({
        name: "mark",
        x: r.x,
        y: r.y,
        width: r.width,
        height: r.height,
      });
    }
    nav.querySelectorAll("[data-rail-icon]").forEach((icon, i) => {
      const control = icon.closest("a,button");
      const r = icon.getBoundingClientRect();
      out.push({
        name:
          control?.getAttribute("aria-label") ??
          control?.textContent?.trim() ??
          `icon ${i}`,
        x: r.x,
        y: r.y,
        width: r.width,
        height: r.height,
      });
    });
    return out;
  });

/** Space above and below the nav group inside the rail. */
const groupGaps = (page: Page) =>
  rail(page).evaluate((nav) => {
    const mark = nav.querySelector('[data-testid="rail-mark"]')!.parentElement!;
    const group = nav.querySelector('[data-testid="rail-group"]')!;
    const footer = nav.querySelector('[data-testid="rail-footer"]')!;
    const g = group.getBoundingClientRect();
    const f = footer.getBoundingClientRect();
    return {
      above: g.top - mark.getBoundingClientRect().bottom,
      // the group's centre against the window's
      offCentre: g.top + g.height / 2 - nav.getBoundingClientRect().height / 2,
      below: f.top - g.bottom,
      // the footer rests on the rail's bottom padding
      footerInset:
        nav.getBoundingClientRect().bottom -
        f.bottom -
        parseFloat(getComputedStyle(nav).paddingBottom),
    };
  });

const centred = (gaps: {
  above: number;
  below: number;
  footerInset: number;
  offCentre: number;
}) =>
  Math.abs(gaps.offCentre) <= 1 &&
  Math.abs(gaps.footerInset) <= 1 &&
  gaps.above > 8;

function moved(rest: Box[], open: Box[]): string[] {
  const out: string[] = [];
  if (rest.length < 13) out.push(`only ${rest.length} rail parts read`);
  if (open.length !== rest.length) out.push("the open rail has other parts");
  rest.forEach((a, i) => {
    const b = open[i];
    if (!b) return;
    const dx = Math.abs(a.x - b.x);
    const dy = Math.abs(a.y - b.y);
    const ds = Math.abs(a.width - b.width) + Math.abs(a.height - b.height);
    if (dx > TOL || dy > TOL || ds > TOL) {
      out.push(
        `${a.name}: moved ${dx.toFixed(2)} x, ${dy.toFixed(2)} y, resized ${ds.toFixed(2)}`,
      );
    }
  });
  return out;
}

for (const reduce of [false, true]) {
  for (const width of WIDTHS) {
    test(`${width}${reduce ? " Reduce Motion" : ""}: opening the rail moves nothing and the group is centred`, async ({
      browser,
    }) => {
      const context = await browser.newContext({
        viewport: { width, height: width >= 1024 ? 900 : 1133 },
        reducedMotion: reduce ? "reduce" : "no-preference",
      });
      const page = await context.newPage();
      await signIn(page);
      await expect(rail(page)).toHaveAttribute("data-expanded", "false");
      await page.mouse.move(width - 20, 450);
      await page.waitForTimeout(300);
      const rest = await boxes(page);
      const restGaps = await groupGaps(page);
      expect(
        centred(restGaps),
        `collapsed: the group is centred (${JSON.stringify(restGaps)})`,
      ).toBe(true);

      await page.mouse.move(36, 450);
      await expect(rail(page)).toHaveAttribute("data-expanded", "true");
      await page.waitForTimeout(300);
      expect((await rail(page).boundingBox())!.width).toBeCloseTo(244, 0);
      const open = await boxes(page);
      expect(moved(rest, open)).toEqual([]);
      const openGaps = await groupGaps(page);
      expect(
        centred(openGaps),
        `open: the group is centred (${JSON.stringify(openGaps)})`,
      ).toBe(true);
      await context.close();
    });
  }
}

test("Escape closes the open rail and a pointer still on it does not reopen it", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await signIn(page);
  const explore = rail(page).getByRole("link", { name: "Discover" });
  const box = (await explore.boundingBox())!;
  const y = box.y + box.height / 2;
  // start over the content: Playwright's pointer begins at 0,0, on the rail
  await page.mouse.move(700, 450);
  await page.mouse.move(36, y, { steps: 4 });
  await expect(rail(page)).toHaveAttribute("data-expanded", "true");
  // onto a label of the open panel, then Escape
  await page.mouse.move(150, y, { steps: 4 });
  await page.waitForTimeout(200);
  await page.keyboard.press("Escape");
  await expect(rail(page)).toHaveAttribute("data-expanded", "false");
  // back to the icons and around them: the panel stays shut
  for (const [x, dy] of [
    [120, 4],
    [60, 6],
    [30, 40],
    [36, 96],
    [200, 150],
    [52, 150],
  ] as const) {
    await page.mouse.move(x, y + dy, { steps: 4 });
    await page.waitForTimeout(150);
    await expect(rail(page)).toHaveAttribute("data-expanded", "false");
  }
  // leaving the rail and coming back opens it again
  await page.mouse.move(700, 450, { steps: 3 });
  await page.mouse.move(36, 450, { steps: 3 });
  await expect(rail(page)).toHaveAttribute("data-expanded", "true");
});
