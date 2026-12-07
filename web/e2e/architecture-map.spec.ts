// Open-source edition, Self-Host: the architecture map in three.js. The commercial build has no such section, so there the spec
// checks it is absent; on the open-source build (NEXT_PUBLIC_EDITION=open-source) it checks the canvas draws its illustrated
// tiles crisply, a tile shows its role on hover, tap and Enter, Reduce Motion holds a still, and the layout stacks on an iPad in
// portrait and a phone with every name whole and the card never over the row above.
import { expect, test, type Page } from "@playwright/test";
import {
  LINKS,
  NODES,
  ZONES,
} from "../src/components/landing/open-source/architecture/services";
import { motionOff, noWebGL } from "./slideshow-helpers";

const OPEN_SOURCE = process.env.NEXT_PUBLIC_EDITION === "open-source";
const MAP = '[data-testid="architecture-diagram"]';
const CARD = '[data-testid="architecture-card"]';
const COMMON_ROLE =
  "The whole product API: auth, social, orders; authorizes every upload and stores every decision.";

test.setTimeout(120_000);

// `still` keeps the page's entrance animations off, as geometry specs do; the flow spec runs with them on.
async function open(page: Page, width: number, height: number, still = true) {
  if (still) await motionOff(page);
  await page.setViewportSize({ width, height });
  await page.goto("/");
  const map = page.locator(MAP);
  await map.scrollIntoViewIfNeeded();
  return map;
}

async function ready(page: Page) {
  await expect(page.locator(`${MAP}[data-status="ready"]`)).toBeVisible({
    timeout: 60_000,
  });
  await page.waitForTimeout(400);
}

// How many distinct colours a screenshot holds: a blank or flat canvas holds a handful, the drawn map holds hundreds.
async function colours(page: Page, shot: Buffer): Promise<number> {
  return page.evaluate(async (b64) => {
    const img = new Image();
    img.src = `data:image/png;base64,${b64}`;
    await img.decode();
    const c = document.createElement("canvas");
    c.width = img.width;
    c.height = img.height;
    const ctx = c.getContext("2d")!;
    ctx.drawImage(img, 0, 0);
    const data = ctx.getImageData(0, 0, c.width, c.height).data;
    const seen = new Set<number>();
    for (let i = 0; i < data.length; i += 4 * 7)
      seen.add((data[i] << 16) | (data[i + 1] << 8) | data[i + 2]);
    return seen.size;
  }, shot.toString("base64"));
}

// The illustrations are drawn at least as large as they show, so they are never magnified (blurred) at this width.
async function crisp(page: Page) {
  const frame = page.locator('[data-testid="architecture-frame"]');
  await expect
    .poll(async () => Number(await frame.getAttribute("data-icon-texture")))
    .toBeGreaterThan(0);
  const shown = Number(await frame.getAttribute("data-icon-px"));
  const drawn = Number(await frame.getAttribute("data-icon-texture"));
  const ratio = await page.evaluate(() => window.devicePixelRatio);
  expect(shown).toBeGreaterThan(40);
  expect(drawn).toBeGreaterThanOrEqual(Math.floor(shown * ratio));
}

// No name on the map is cut short.
async function wholeNames(page: Page) {
  const cut = await page
    .locator(`${MAP} li > button`)
    .evaluateAll((els) =>
      els
        .filter((el) => el.scrollWidth > el.clientWidth + 1)
        .map((el) => el.textContent),
    );
  expect(cut).toEqual([]);
}

test.describe("Architecture map", () => {
  if (!OPEN_SOURCE) {
    test("is only in the open-source edition", async ({ page }) => {
      await motionOff(page);
      await page.goto("/");
      await expect(page.locator(MAP)).toHaveCount(0);
      await expect(page.locator("#self-host")).toHaveCount(0);
    });
  } else {
    openSourceBuild();
  }
});

function openSourceBuild() {
  test.describe("open-source build", () => {
    test("draws the scene on a canvas with every service labelled", async ({
      page,
    }) => {
      await open(page, 1280, 900);
      await ready(page);
      const canvas = page.locator('[data-testid="architecture-canvas"]');
      const box = (await canvas.boundingBox())!;
      expect(box.width).toBeGreaterThan(1000);
      expect(box.height).toBeGreaterThan(400);
      expect(await colours(page, await canvas.screenshot())).toBeGreaterThan(
        150,
      );
      await expect(page.locator(MAP)).toHaveAttribute("data-layout", "wide");
      await crisp(page);
      for (const zone of ZONES)
        await expect(
          page.locator(`${MAP} [data-zone="${zone.id}"]`),
        ).toHaveText(zone.label);
      await expect(page.locator(`${MAP} li > button`)).toHaveCount(
        NODES.length,
      );
      for (const label of [
        "Flutter app",
        "Next.js web",
        "api/common",
        "api/uploads",
        "api/segmentation",
        "api/moderation",
        "api/commerce",
        "api/media",
        "Postgres",
        "Redis",
        "Kafka",
        "Object storage",
      ])
        await expect(
          page.getByRole("button", { name: label, exact: true }),
        ).toBeVisible();
    });

    test("hover shows a block's role and the pointer leaving hides it", async ({
      page,
    }) => {
      await open(page, 1280, 900);
      await ready(page);
      const common = page.getByRole("button", { name: "api/common" });
      await expect(common).toHaveCSS("cursor", "pointer");
      await common.hover();
      await expect(page.locator(CARD)).toBeVisible();
      await expect(page.locator(CARD)).toContainText(COMMON_ROLE);
      await page.mouse.move(5, 5);
      await expect(page.locator(CARD)).toBeHidden();
    });

    test("pointing at the tile itself, above its name, shows the role too", async ({
      page,
    }) => {
      await open(page, 1280, 900);
      await ready(page);
      const box = (await page
        .getByRole("button", { name: "Kafka", exact: true })
        .boundingBox())!;
      await page.mouse.move(box.x + box.width / 2, box.y - 30);
      await expect(page.locator(CARD)).toContainText("The shared bus");
      await expect(
        page.locator('[data-testid="architecture-canvas"]'),
      ).toHaveCSS("cursor", "pointer");
    });

    test("a keyboard user reaches every block, sees the focus ring and opens the card with Enter", async ({
      page,
    }) => {
      await open(page, 1280, 900);
      await ready(page);
      await page.getByRole("button", { name: "Flutter app" }).focus();
      await page.keyboard.press("Tab");
      const focused = page.locator(":focus");
      await expect(focused).toHaveAttribute("data-node", /./);
      expect(
        await focused.evaluate((el) => getComputedStyle(el).outlineWidth),
      ).toBe("2px");
      await page.keyboard.press("Enter");
      await expect(focused).toHaveAttribute("aria-expanded", "true");
      await expect(page.locator(CARD)).toBeVisible();
      await page.keyboard.press("Escape");
      await expect(page.locator(CARD)).toBeHidden();
    });

    test("a block has a name and a description a screen reader reads", async ({
      page,
    }) => {
      await open(page, 1280, 900);
      await ready(page);
      const buttons = page.locator(`${MAP} li > button`);
      const count = await buttons.count();
      for (let i = 0; i < count; i++) {
        const info = await buttons.nth(i).evaluate((el) => {
          const target = document.getElementById(
            el.getAttribute("aria-describedby") ?? "",
          );
          return {
            name: el.textContent?.trim() ?? "",
            description: target?.textContent?.trim() ?? "",
          };
        });
        expect(info.name.length).toBeGreaterThan(1);
        expect(info.description.length).toBeGreaterThan(20);
      }
    });

    for (const [name, width, height] of [
      ["iPad portrait", 744, 1133],
      ["phone", 390, 844],
    ] as const) {
      test(`${name}: stacks the groups, a tap shows the role, nothing overflows`, async ({
        browser,
      }) => {
        const context = await browser.newContext({
          viewport: { width, height },
          hasTouch: true,
          isMobile: true,
          userAgent:
            "Mozilla/5.0 (iPad; CPU OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
        });
        const page = await context.newPage();
        await open(page, width, height);
        await ready(page);
        await expect(page.locator(MAP)).toHaveAttribute("data-layout", "bands");
        const overflow = await page.evaluate(
          () => document.documentElement.scrollWidth - window.innerWidth,
        );
        expect(overflow).toBeLessThanOrEqual(0);
        await crisp(page);
        await wholeNames(page);
        // A name far from the map's corner: the pressed scale must not pull it out from under the finger.
        for (const [name, role] of [
          ["api/common", COMMON_ROLE],
          ["Kafka", "The shared bus"],
          ["FCM", "Delivers push notifications."],
        ] as const) {
          const chip = page.getByRole("button", { name, exact: true });
          await chip.evaluate((el) => el.scrollIntoView({ block: "center" }));
          await page.waitForTimeout(300);
          const box = (await chip.boundingBox())!;
          await page.touchscreen.tap(
            box.x + box.width / 2,
            box.y + box.height / 2,
          );
          await expect(page.locator(CARD)).toContainText(role);
          await expect(chip).toHaveAttribute("aria-expanded", "true");
          // The card opens below the tile's name: it never covers the row above, and stays inside the map.
          const card = (await page.locator(CARD).boundingBox())!;
          const after = (await chip.boundingBox())!;
          const frame = (await page
            .locator('[data-testid="architecture-frame"]')
            .boundingBox())!;
          expect(card.y).toBeGreaterThanOrEqual(after.y + after.height - 1);
          expect(card.y + card.height).toBeLessThanOrEqual(
            frame.y + frame.height + 1,
          );
          expect(card.x).toBeGreaterThanOrEqual(frame.x);
          expect(card.x + card.width).toBeLessThanOrEqual(
            frame.x + frame.width,
          );
          await page.touchscreen.tap(
            box.x + box.width / 2,
            box.y + box.height / 2,
          );
          await expect(chip).toHaveAttribute("aria-expanded", "false");
        }
        await context.close();
      });
    }

    test("Reduce Motion holds a still: the frame does not change, with the same labels", async ({
      browser,
    }) => {
      const context = await browser.newContext({
        viewport: { width: 1280, height: 900 },
        reducedMotion: "reduce",
      });
      const page = await context.newPage();
      await open(page, 1280, 900);
      await ready(page);
      const canvas = page.locator('[data-testid="architecture-canvas"]');
      const first = await canvas.screenshot();
      await page.waitForTimeout(1200);
      const second = await canvas.screenshot();
      expect(second.equals(first)).toBe(true);
      await expect(page.locator(`${MAP} li > button`)).toHaveCount(
        NODES.length,
      );
      await context.close();
    });

    test("with motion on, light keeps moving while the page is still", async ({
      page,
    }) => {
      await open(page, 1280, 900, false);
      await ready(page);
      const canvas = page.locator('[data-testid="architecture-canvas"]');
      const first = await canvas.screenshot();
      await page.waitForTimeout(1200);
      const second = await canvas.screenshot();
      expect(second.equals(first)).toBe(false);
    });

    test("without WebGL the same services and connections are plain lists", async ({
      page,
    }) => {
      await noWebGL(page);
      await open(page, 1280, 900);
      await expect(
        page.locator(`${MAP}[data-status="unavailable"]`),
      ).toBeVisible();
      await expect(page.locator(`${MAP} [data-node]`)).toHaveCount(
        NODES.length,
      );
      await expect(page.getByText(COMMON_ROLE)).toBeVisible();
      // Every service shows its illustration, loaded, in the page's theme.
      const icons = page.locator(`${MAP} [data-node] img.landing-arch-icon`);
      await expect(icons).toHaveCount(NODES.length * 2);
      const shown = await icons.evaluateAll((imgs) =>
        (imgs as HTMLImageElement[])
          .filter((img) => getComputedStyle(img).display !== "none")
          .map((img) => {
            img.loading = "eager";
            return img.getAttribute("src");
          }),
      );
      expect(shown).toHaveLength(NODES.length);
      for (const img of await icons.all())
        if (await img.isVisible()) {
          await img.scrollIntoViewIfNeeded();
          await expect
            .poll(() =>
              img.evaluate((el) => (el as HTMLImageElement).naturalWidth),
            )
            .toBeGreaterThan(0);
        }
      await expect(
        page.getByRole("list", { name: "Connections" }).getByRole("listitem"),
      ).toHaveCount(LINKS.length);
    });
  });
}
