// apparule.com landing (Figma file A, page Landing · apparule.com): structure,
// anchors, calls to action, Reduced Motion, pictures and the performance
// budget. Runs in TEST_MODE; the landing makes no network call of its own.
import { expect, test, type Page } from "@playwright/test";
import { motionOff } from "./slideshow-helpers";

const SECTION_IDS = [
  "top",
  "marketplace",
  "how-it-works",
  "scenes",
  "designers",
  "fashion-weeks",
  "trust",
  "get-the-app",
];

async function open(page: Page, width = 1440, height = 900) {
  await motionOff(page);
  await page.setViewportSize({ width, height });
  await page.goto("/");
}

test.describe("Landing — structure", () => {
  test("one banner nav, one main, one footer, one h1; every section is in order", async ({
    page,
  }) => {
    await open(page);
    expect(await page.locator("nav[aria-label='Home']").count()).toBe(1);
    expect(await page.locator("main").count()).toBe(1);
    expect(await page.locator("footer").count()).toBe(1);
    await expect(page.locator("h1")).toHaveCount(1);
    await expect(page.locator("h1")).toHaveText("Where Fashion Walks");
    const order = await page.evaluate((ids) => {
      const tops = ids.map((id) => {
        const el = document.getElementById(id);
        return el ? el.getBoundingClientRect().top + window.scrollY : null;
      });
      return tops;
    }, SECTION_IDS);
    expect(order.every((top) => top !== null)).toBe(true);
    expect([...(order as number[])].sort((a, b) => a - b)).toEqual(order);
  });

  test("copy matches the frames: hero, section titles, footer legal line and price note", async ({
    page,
  }) => {
    await open(page);
    for (const text of [
      "The Fashion Social App",
      "Looks from Designers You Follow",
      "From Two Photos to Made to Measure",
      "From Sketch to Runway Walk",
      "Sell Made to Measure without the Back and Forth",
      "Your Body, Your Call",
      "Join Fashion’s Social Runway",
    ]) {
      await expect(
        page.getByText(text, { exact: true }).first(),
      ).toBeAttached();
    }
    await expect(page.locator("footer")).toContainText(
      `© Cuesoft Inc. ${new Date().getFullYear()}. Apparule™ is a Product of Cuesoft Inc. All Rights Reserved.`,
    );
    // prices carry the currency symbol (C60), never a code
    const body = await page.locator("main").innerText();
    expect(body).not.toMatch(/\b(NGN|GBP|USD|EUR)\b/);
    expect(body).toMatch(/₦142,000/);
  });

  test("the old open-source landing is gone from /", async ({ page }) => {
    await open(page);
    await expect(page.getByText("Two photos. A perfect fit.")).toHaveCount(0);
    // the open-source edition's Final call keeps its one Self Host button
    await expect(page.getByRole("link", { name: "Self Host" })).toHaveCount(
      process.env.NEXT_PUBLIC_EDITION === "open-source" ? 1 : 0,
    );
  });
});

test.describe("Landing — navigation and calls to action", () => {
  test("nav links scroll to their sections, clear of the sticky nav", async ({
    page,
  }) => {
    await open(page);
    for (const [name, id] of [
      ["How It Works", "how-it-works"],
      ["Scenes", "scenes"],
      ["For Designers", "designers"],
      ["Trust", "trust"],
    ] as const) {
      await page
        .locator("nav[aria-label='Home']")
        .getByRole("link", { name })
        .click();
      await expect
        .poll(
          () =>
            page.evaluate((target) => {
              const top = document
                .getElementById(target)!
                .getBoundingClientRect().top;
              const nav = document
                .querySelector("nav[aria-label='Home']")!
                .getBoundingClientRect().height;
              return Math.abs(top - nav);
            }, id),
          { message: `${id} lands under the nav` },
        )
        .toBeLessThan(2);
    }
  });

  test("the nav takes the surface and a hairline once the page scrolls", async ({
    page,
  }) => {
    await open(page);
    const nav = page.locator("nav[aria-label='Home']");
    await expect(nav).toHaveAttribute("data-state", "top");
    await page.evaluate(() => window.scrollTo(0, 600));
    await expect(nav).toHaveAttribute("data-state", "scrolled");
    await page.evaluate(() => window.scrollTo(0, 0));
    await expect(nav).toHaveAttribute("data-state", "top");
  });

  test("Get the App scrolls to the badges; Join as a Designer goes to /signin; each badge links to its listing", async ({
    page,
  }) => {
    await open(page);
    await page
      .locator("nav[aria-label='Home']")
      .getByRole("link", { name: "Get the App" })
      .click();
    await expect(page.locator("#get-the-app")).toBeInViewport();
    // Google Play is listed (STORE_URLS), so its badge is a link to the listing
    await expect(
      page.getByRole("link", { name: "Get it on Google Play" }),
    ).toHaveCount(2);
    await expect(
      page.getByRole("link", { name: "Get it on Google Play" }).first(),
    ).toHaveAttribute(
      "href",
      "https://play.google.com/store/apps/details?id=io.cuesoft.apparule",
    );
    // the App Store is listed too
    await expect(
      page.getByRole("link", { name: "Download on the App Store" }),
    ).toHaveCount(2);
    await expect(
      page.getByRole("link", { name: "Download on the App Store" }).first(),
    ).toHaveAttribute(
      "href",
      "https://apps.apple.com/app/apparule/id6844109334",
    );
    await page.goto("/");
    await page.getByRole("link", { name: "Join as a Designer" }).click();
    await page.waitForURL("**/signin");
  });

  test("footer links keep the targets the site already uses", async ({
    page,
  }) => {
    await open(page);
    const footer = page.locator("footer");
    for (const [name, href] of [
      ["Privacy policy", "https://privacy.cuesoft.io/apparule/"],
      ["Terms of use", "https://terms.cuesoft.io/apparule/"],
      ["Help centre", "https://cuesoft.gitbook.io/apparule"],
      ["Delete my account", "/delete-account"],
      ["How it works", "#how-it-works"],
    ] as const) {
      await expect(
        footer.getByRole("link", { name, exact: true }),
      ).toHaveAttribute("href", href);
    }
  });
});

test.describe("Landing — states", () => {
  test("links and buttons show the pointer, a hover change and a focus ring", async ({
    page,
  }) => {
    await open(page);
    const cta = page
      .locator("nav[aria-label='Home']")
      .getByRole("link", { name: "Get the App" });
    expect(await cta.evaluate((el) => getComputedStyle(el).cursor)).toBe(
      "pointer",
    );
    const before = await cta.evaluate(
      (el) => getComputedStyle(el).backgroundColor,
    );
    await cta.hover();
    await page.waitForTimeout(350);
    const after = await cta.evaluate(
      (el) => getComputedStyle(el).backgroundColor,
    );
    expect(after, "hover changes the fill").not.toBe(before);
    await page.keyboard.press("Tab");
    await page.keyboard.press("Tab");
    const ring = await page.evaluate(() => {
      const el = document.activeElement as HTMLElement;
      const style = getComputedStyle(el);
      return { width: style.outlineWidth, style: style.outlineStyle };
    });
    expect(ring.style).toBe("solid");
    expect(parseFloat(ring.width)).toBeGreaterThanOrEqual(2);
  });

  const view = { name: "desktop", width: 1280, height: 800 };

  const theme = "light";
  test(`${theme}: the ground, surface and text are the Figma variables`, async ({
    page,
  }) => {
    await page.addInitScript(
      (t) => localStorage.setItem("apparule.theme", t),
      theme,
    );
    await open(page);
    const read = await page.evaluate(() => {
      const root = document.querySelector<HTMLElement>(".landing")!;
      const style = getComputedStyle(root);
      return [
        "--ln-ground",
        "--ln-surface",
        "--ln-text",
        "--ln-accent",
        "--ln-line",
      ].map((v) => {
        const hex = style.getPropertyValue(v).trim().toLowerCase();
        // the stylesheet may minify #ffffff to #fff
        return hex.length === 4
          ? `#${[...hex.slice(1)].map((c) => c + c).join("")}`
          : hex;
      });
    });
    expect(read).toEqual([
      "#eef1f6",
      "#ffffff",
      "#1e2433",
      "#6d5be8",
      "#dde2eb",
    ]);
  });
});

test.describe("Landing — cards match the in-app redesigns", () => {
  test("feed post: solid 2 px story ring, hanger Save, tabular counts, the app's fonts", async ({
    page,
  }) => {
    await open(page);
    const post = page.locator(
      "#marketplace article[aria-label^='Sample post']",
    );
    await post.scrollIntoViewIfNeeded();
    const ring = post.locator("[data-kind='unseen'][data-size='32']");
    const ringStyle = await ring.evaluate((el) => {
      const style = getComputedStyle(el.firstElementChild!);
      const box = el.getBoundingClientRect();
      const photo = el.lastElementChild!.getBoundingClientRect();
      return {
        border: style.borderTopStyle,
        width: style.borderTopWidth,
        box: box.width,
        photo: photo.width,
      };
    });
    expect(ringStyle).toEqual({
      border: "solid",
      width: "2px",
      box: 32,
      photo: 24,
    });
    await expect(post.locator("svg[data-glyph]")).toHaveCount(7);
    await expect(post.locator("svg[data-glyph='hanger']")).toHaveCount(1);
    await expect(post.locator("svg[data-glyph='menu']")).toHaveCount(1);
    const type = await post.evaluate((el) => {
      const find = (text: string) =>
        [...el.querySelectorAll("span")].find(
          (s) => s.textContent === text && s.children.length === 0,
        )!;
      const read = (node: Element) => {
        const style = getComputedStyle(node);
        return {
          family: style.fontFamily,
          numeric: style.fontVariantNumeric,
        };
      };
      return { count: read(find("1.9k")), price: read(find("£720")) };
    });
    for (const role of [type.count, type.price]) {
      expect(role.numeric).toContain("tabular-nums");
      expect(role.family).toContain("Space Grotesk");
    }
    const caption = await post
      .locator("p")
      .first()
      .evaluate((el) => {
        return getComputedStyle(el).fontFamily;
      });
    expect(caption).toContain("Plus Jakarta Sans");
  });
});

test.describe("Landing — pictures and performance budget", () => {
  test("every picture loads and has its size on the tag", async ({ page }) => {
    const failed: string[] = [];
    page.on("response", (response) => {
      if (response.status() >= 400)
        failed.push(`${response.status()} ${response.url()}`);
    });
    await open(page, 1440, 900);
    await page.evaluate(async () => {
      for (let y = 0; y < document.body.scrollHeight; y += 600) {
        window.scrollTo(0, y);
        await new Promise((r) => setTimeout(r, 40));
      }
    });
    // a picture below the first screen has no file until it is near or the page has settled (use-near.ts)
    await page.waitForFunction(
      () => !document.querySelector(".landing img[src^='data:image/gif']"),
    );
    await page.waitForLoadState("networkidle");
    expect(failed).toEqual([]);
    const bad = await page.evaluate(() =>
      [
        ...document.querySelectorAll<HTMLImageElement>(
          ".landing img[src^='/landing/']",
        ),
      ]
        .filter(
          (img) =>
            !img.width ||
            !img.height ||
            (img.complete &&
              img.naturalWidth === 0 &&
              getComputedStyle(img).display !== "none" &&
              img.closest("[hidden]") === null &&
              img.offsetParent !== null),
        )
        .map((img) => img.src),
    );
    expect(bad).toEqual([]);
  });

  test("first load at 1440 stays within the picture budget before any scroll", async ({
    page,
  }) => {
    const [width, height, budget] = [1440, 900, 700_000] as const;
    const bytes: number[] = [];
    page.removeAllListeners("response");
    page.on("response", async (response) => {
      if (/\.(webp|avif|png|svg)(\?|$)/.test(response.url())) {
        const body = await response.body().catch(() => null);
        if (body) bytes.push(body.length);
      }
    });
    await page.setViewportSize({ width, height });
    await page.goto("/", { waitUntil: "networkidle" });
    const total = bytes.reduce((sum, n) => sum + n, 0);
    expect(total, `${width}px: picture bytes before scrolling`).toBeLessThan(
      budget,
    );
  });

  test("no long task while scrolling the top of the page, and the only canvases are the garment and body scenes (and the open-source edition's architecture map)", async ({
    page,
  }) => {
    await open(page);
    const longTasks = await page.evaluate(async () => {
      let count = 0;
      const observer = new PerformanceObserver((list) => {
        count += list
          .getEntries()
          .filter((entry) => entry.duration > 120).length;
      });
      observer.observe({ type: "longtask", buffered: false });
      for (let y = 0; y < 3000; y += 150) {
        window.scrollTo(0, y);
        await new Promise((r) => requestAnimationFrame(() => r(null)));
      }
      observer.disconnect();
      return count;
    });
    expect(longTasks).toBe(0);
    expect(
      await page.locator("canvas").evaluateAll(
        (els) =>
          els.filter(
            (el) =>
              !el.closest("[data-testid^='fashion']") &&
              !el.closest("[data-scene]") &&
              // the open-source edition's Self-Host map (C89)
              !el.closest("[data-testid='architecture-diagram']"),
          ).length,
      ),
    ).toBe(0);
    await expect(page.locator("[data-scene] canvas")).toHaveCount(2);
  });

  test("no console errors on load", async ({ page }) => {
    const errors: string[] = [];
    page.on("console", (message) => {
      if (message.type() === "error") errors.push(message.text());
    });
    await open(page);
    await page.waitForLoadState("networkidle");
    expect(errors).toEqual([]);
  });
});
