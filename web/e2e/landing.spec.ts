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
      "© Cuesoft Inc. 2026. Apparule™ is a Product of Cuesoft Inc. All Rights Reserved.",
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

  test("Get the App scrolls to the badges; Join as a Designer goes to /signin; the App Store badge is a picture until a listing exists", async ({
    page,
  }) => {
    await open(page);
    await page
      .locator("nav[aria-label='Home']")
      .getByRole("link", { name: "Get the App" })
      .click();
    await expect(page.locator("#get-the-app")).toBeInViewport();
    // the App Store has no listing yet, so its badge is not a control; Google Play links to the live listing
    await expect(
      page.getByRole("img", { name: "Download on the App Store" }),
    ).toHaveCount(2);
    await expect(page.getByRole("link", { name: /App Store/ })).toHaveCount(0);
    const play = page.getByRole("link", { name: "Get it on Google Play" });
    await expect(play).toHaveCount(2);
    await expect(play.first()).toHaveAttribute(
      "href",
      "https://play.google.com/store/apps/details?id=io.cuesoft.apparule",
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

  test("Reduce Motion shows each scene's finished poster with no pin and no canvas", async ({
    page,
  }) => {
    await page.emulateMedia({ reducedMotion: "reduce" });
    await open(page);
    await expect(
      page.getByRole("heading", { name: "From Sketch to Runway Walk" }),
    ).toBeVisible();
    await expect(page.getByText("Still frame on phones.")).toHaveCount(0);
    const scenes = await page.evaluate(() =>
      [...document.querySelectorAll<HTMLElement>("[data-scene]")].map(
        (track) => {
          const stage = track.querySelector<HTMLElement>("[data-stage]")!;
          return {
            collapsed: Math.abs(track.offsetHeight - stage.offsetHeight) <= 1,
            stage: getComputedStyle(stage).position,
            canvases: track.querySelectorAll("canvas").length,
            finished: [
              ...track.querySelectorAll("img[data-scene-poster='end']"),
            ].filter((img) => img.getClientRects().length > 0).length,
          };
        },
      ),
    );
    expect(scenes).toEqual(
      Array(2).fill({
        collapsed: true,
        stage: "static",
        canvases: 0,
        finished: 1,
      }),
    );
    const transitions = await page.evaluate(
      () =>
        [
          ...document.querySelectorAll<HTMLElement>(
            ".landing a, .landing button",
          ),
        ].filter((el) => {
          const style = getComputedStyle(el);
          return (
            style.transitionProperty !== "none" &&
            parseFloat(style.transitionDuration) > 0
          );
        }).length,
    );
    expect(transitions, "no transition runs under Reduce Motion").toBe(0);
  });

  test("without Reduce Motion each scene is a pinned stage with 70svh of scrub, the garment and body each on a canvas", async ({
    page,
  }) => {
    await open(page);
    await expect(
      page.getByRole("heading", { name: "From Sketch to Runway Walk" }),
    ).toBeVisible();
    await expect(page.locator("[data-scene] canvas")).toHaveCount(2);
    const scenes = await page.evaluate(() =>
      [...document.querySelectorAll<HTMLElement>("[data-scene]")].map(
        (track) => {
          const stage = track.querySelector<HTMLElement>("[data-stage]")!;
          return {
            id: track.dataset.scene,
            scrub: Math.round(
              ((track.offsetHeight - stage.offsetHeight) / window.innerHeight) *
                100,
            ),
            stage: getComputedStyle(stage).position,
            canvases: track.querySelectorAll("canvas").length,
          };
        },
      ),
    );
    expect(scenes).toEqual(
      ["garment", "body"].map((id) => ({
        id,
        scrub: 70,
        stage: "sticky",
        canvases: 1,
      })),
    );
  });

  for (const view of [
    { name: "desktop", width: 1280, height: 800 },
    { name: "tablet", width: 834, height: 1112 },
    { name: "iPad portrait", width: 744, height: 1133 },
    { name: "phone", width: 390, height: 844 },
  ]) {
    test(`${view.name}: the first card starts one header gap under the subtitle, each stage pins under the nav and fits the window`, async ({
      page,
    }) => {
      await open(page, view.width, view.height);
      await page.waitForSelector("[data-scene]");
      const gap = await page.evaluate(() => {
        const sub = document
          .getElementById("scenes-heading")!
          .nextElementSibling!.getBoundingClientRect();
        const first = document.querySelector("[data-scene]")!;
        const track = first.getBoundingClientRect();
        const stage = first
          .querySelector("[data-stage]")!
          .getBoundingClientRect();
        const box = first.querySelector("[data-grid]")!.getBoundingClientRect();
        // the card where it starts: its place in the stage, from the track's top
        return track.top + (box.top - stage.top) - sub.bottom;
      });
      // the header-to-content gap of the band: 64 from 1180, 48 from 744, 40 below
      const want = view.width >= 1180 ? 64 : view.width >= 744 ? 48 : 40;
      expect(Math.abs(gap - want)).toBeLessThanOrEqual(1);
      for (const id of ["garment", "body"]) {
        await page.evaluate((scene) => {
          const track = document.querySelector<HTMLElement>(
            `[data-scene="${scene}"]`,
          )!;
          const stage = track.querySelector<HTMLElement>("[data-stage]")!;
          const travel = track.offsetHeight - stage.offsetHeight;
          window.scrollTo(
            0,
            track.getBoundingClientRect().top +
              scrollY -
              parseFloat(getComputedStyle(stage).top) +
              travel / 2,
          );
        }, id);
        const state = await page.evaluate((scene) => {
          const track = document.querySelector<HTMLElement>(
            `[data-scene="${scene}"]`,
          )!;
          const nav = document
            .querySelector("nav[aria-label='Home']")!
            .getBoundingClientRect().bottom;
          const stage = track
            .querySelector<HTMLElement>("[data-stage]")!
            .getBoundingClientRect();
          const box = track
            .querySelector("[data-scene-canvas]")!
            .getBoundingClientRect();
          const text = track
            .querySelector("[data-scene-text]")!
            .getBoundingClientRect();
          return {
            nav,
            stageTop: stage.top,
            stageBottom: stage.bottom,
            top: Math.min(box.top, text.top),
            bottom: Math.max(box.bottom, text.bottom),
            left: Math.min(box.left, text.left),
            right: Math.max(box.right, text.right),
            overflowX: document.documentElement.scrollWidth - window.innerWidth,
            innerWidth: window.innerWidth,
            innerHeight: window.innerHeight,
          };
        }, id);
        // pinned under the nav, the canvas and its text fully inside the window, never wider than it
        // the stage is the card's height and pinned under the nav, inside the window
        expect(state.stageTop, `${id} pinned top`).toBeGreaterThanOrEqual(
          state.nav - 1,
        );
        expect(state.stageBottom, `${id} pinned bottom`).toBeLessThanOrEqual(
          state.innerHeight + 1,
        );
        expect(state.top, `${id} top`).toBeGreaterThanOrEqual(state.nav);
        expect(state.bottom, `${id} bottom`).toBeLessThanOrEqual(
          state.innerHeight,
        );
        expect(state.left).toBeGreaterThanOrEqual(0);
        expect(state.right).toBeLessThanOrEqual(state.innerWidth);
        expect(state.overflowX).toBeLessThanOrEqual(0);
      }
    });
  }

  for (const theme of ["light", "dark"] as const) {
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
      expect(read).toEqual(
        theme === "light"
          ? ["#eef1f6", "#ffffff", "#1e2433", "#6d5be8", "#dde2eb"]
          : ["#1b2130", "#242b3b", "#eef1f6", "#a296f4", "#3a4358"],
      );
    });
  }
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
    const ring = post.locator("[data-story-ring]");
    const ringStyle = await ring.evaluate((el) => {
      const style = getComputedStyle(el);
      const box = el.getBoundingClientRect();
      const photo = el.firstElementChild!.getBoundingClientRect();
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

  test("the feed post's controls are 44 px targets and the sample is not interactive", async ({
    page,
  }) => {
    await open(page);
    const post = page.locator(
      "#marketplace article[aria-label^='Sample post']",
    );
    const sizes = await post
      .locator("div[aria-hidden='true'] > span[data-display]")
      .evaluateAll((els) =>
        els.map((el) => {
          const box = el.getBoundingClientRect();
          return [Math.round(box.width), Math.round(box.height)];
        }),
      );
    expect(sizes.length).toBeGreaterThanOrEqual(5);
    for (const [width, height] of sizes) {
      expect(width).toBeGreaterThanOrEqual(44);
      expect(height).toBe(44);
    }
    await expect(post.locator("button, a")).toHaveCount(0);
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

  test("only the hero film's poster loads eagerly; every picture waits for the scroll", async ({
    page,
  }) => {
    await open(page, 1440, 900);
    const { tags, poster, preloads } = await page.evaluate(() => ({
      tags: [
        ...document.querySelectorAll<HTMLImageElement>(
          ".landing img[src^='/landing/']",
        ),
      ].map((img) => ({
        src: img.getAttribute("src")!,
        loading: img.loading,
        priority: img.fetchPriority,
      })),
      poster: document
        .querySelector("#top video[data-testid='runway-video']")
        ?.getAttribute("poster"),
      preloads: [
        ...document.querySelectorAll<HTMLLinkElement>(
          "link[rel='preload'][as='image']",
        ),
      ].map((link) => ({
        href: link.getAttribute("href"),
        priority: link.fetchPriority,
      })),
    }));
    expect(tags.length, "pictures read").toBeGreaterThan(5);
    expect(tags.filter((tag) => tag.loading === "eager")).toEqual([]);
    expect(tags.filter((tag) => tag.priority === "high")).toEqual([]);
    expect(poster).toBe("/landing/runway/hero-walk-first.avif");
    // the poster is the one picture fetched first (the badges' artwork is preloaded at the normal priority)
    expect(preloads.filter((link) => link.priority === "high")).toEqual([
      { href: "/landing/runway/hero-walk-first.avif", priority: "high" },
    ]);
  });

  test("first load at 1440 and at 393 stays within the picture budget before any scroll", async ({
    page,
  }) => {
    for (const [width, height, budget] of [
      [1440, 900, 700_000],
      [393, 852, 450_000],
    ] as const) {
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
    }
  });

  test("no long task while scrolling the top of the page, and the only canvases are the garment and body scenes (and the open-source edition's architecture map)", async ({
    page,
  }) => {
    await open(page);
    // the scroll is measured, not the hydration still running after load: wait until the main thread has been quiet for 500 ms
    await page.evaluate(
      () =>
        new Promise<void>((resolve) => {
          let quiet = setTimeout(resolve, 500);
          const observer = new PerformanceObserver(() => {
            clearTimeout(quiet);
            quiet = setTimeout(resolve, 500);
          });
          observer.observe({ type: "longtask", buffered: true });
          setTimeout(resolve, 8_000);
        }),
    );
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
