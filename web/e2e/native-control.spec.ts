// A video on the landing never paints a native control: no `controls`, no
// start-playback disc, no play overlay. It holds for every video of the page,
// the hero film and the walk of each Fashion Weeks show: with scripts off and in
// the gap before hydration (the server HTML, where only the hero film is a
// <video>), and once each walk is live. The `no-native-controls` class is what
// hides the engine's own controls (WebKit lays a start-playback disc over a bare
// video), so every video tag carries it, and its pseudo-elements compute to
// display none. The check can fail: a video that shows its controls, or that
// has lost the class, is seen by it. The page is also scanned for any native
// select, datalist, date, time or date-time control.
import { expect, test, type Browser, type Page } from "@playwright/test";
import sharp from "sharp";
import { RUNWAY_EVENTS } from "../src/components/landing/runway-events";
import { WIDTHS, viewOptions } from "./slideshow-helpers";

// Phone, both iPad widths and desktop; the touch views carry touch emulation and the device's user agent in WebKit too, where the start-playback control and the coarse-pointer rules differ.
const VIEWS = WIDTHS.filter((view) =>
  [390, 744, 834, 1440].includes(view.width),
);
const SHOWS = RUNWAY_EVENTS.map((e) => e.id);
const FIRST = SHOWS[0];
const HIDE_BADGE = "nextjs-portal{display:none !important}";

/** Every video tag of an HTML string, with its attributes. */
function videoTags(html: string): string[] {
  return [...html.matchAll(/<video\b[^>]*>/gi)].map((m) => m[0]);
}

/** What a live page says about each of its videos' native controls. */
async function audit(page: Page) {
  return page.evaluate(() => {
    const pseudos = [
      "::-webkit-media-controls",
      "::-webkit-media-controls-enclosure",
      "::-webkit-media-controls-panel",
      "::-webkit-media-controls-overlay-play-button",
      "::-webkit-media-controls-start-playback-button",
    ];
    const rules: CSSStyleRule[] = [];
    const collect = (list: CSSRuleList) => {
      for (const rule of list) {
        if ("selectorText" in rule && "style" in rule)
          rules.push(rule as CSSStyleRule);
        if ("cssRules" in rule) collect((rule as CSSGroupingRule).cssRules);
      }
    };
    for (const sheet of document.styleSheets) {
      try {
        collect(sheet.cssRules);
      } catch {
        // a cross-origin sheet is not ours
      }
    }
    const hides = (video: Element, pseudo: string) =>
      rules.some((rule) =>
        rule.selectorText.split(",").some((part) => {
          const selector = part.trim();
          if (!selector.endsWith(pseudo)) return false;
          const base = selector.slice(0, -pseudo.length);
          return (
            base.length > 0 &&
            video.matches(base) &&
            rule.style.getPropertyValue("display") === "none" &&
            rule.style.getPropertyPriority("display") === "important"
          );
        }),
      );
    return [...document.querySelectorAll("video")].map((v) => ({
      id:
        v.getAttribute("data-testid") ??
        v.closest("[data-event]")?.getAttribute("data-event") ??
        "video",
      // the attribute: WebKit reports the property true for a video with scripts off, and the class below is what hides its controls
      controls: v.hasAttribute("controls"),
      hasClass: v.classList.contains("no-native-controls"),
      // an engine's computed style for these pseudo-elements is not a reading of the rules (Chromium answers "block" for all), so the rules are read: each pseudo-element must be display none !important for this video
      shown: pseudos.filter((p) => !hides(v, p)),
    }));
  });
}

function findings(rows: Awaited<ReturnType<typeof audit>>) {
  return rows.flatMap((r) => [
    ...(r.controls ? [`${r.id}: has the controls attribute`] : []),
    ...(r.hasClass ? [] : [`${r.id}: lacks no-native-controls`]),
    ...r.shown.map((p) => `${r.id}: ${p} is shown`),
  ]);
}

/** Scrolls the stage to a show. */
async function scrollToShow(page: Page, id: string) {
  await page.evaluate((show) => {
    const track = document.querySelector<HTMLElement>(
      '[data-track="fashion-weeks"]',
    )!;
    const stage = track.querySelector<HTMLElement>("[data-stage]")!;
    const events = [...track.querySelectorAll("[data-event]")];
    const i = events.findIndex((e) => e.getAttribute("data-event") === show);
    const pin = parseFloat(getComputedStyle(stage).top);
    const travel = track.offsetHeight - stage.offsetHeight;
    window.scrollTo(
      0,
      track.getBoundingClientRect().top +
        window.scrollY -
        pin +
        ((i + 0.5) / events.length) * travel,
    );
  }, id);
}

/**
 * Scrolls the stage to a show and waits until its walk is drawn. WebKit on
 * Linux refuses a walk now and then (media error 4, the pipeline busy with the
 * neighbouring walks) and the page then drops that walk for its still; the
 * show is left, so its walk unmounts, and come back to, so it is asked again.
 */
async function drawShow(page: Page, id: string) {
  const away = SHOWS[(SHOWS.indexOf(id) + 3) % SHOWS.length];
  for (let attempt = 0; ; attempt++) {
    await scrollToShow(page, id);
    try {
      await page.waitForSelector(`[data-event="${id}"] video[data-drawn]`, {
        timeout: attempt < 6 ? 10_000 : 30_000,
      });
      return;
    } catch (error) {
      if (attempt >= 6) throw error;
      await scrollToShow(page, away);
      await page.waitForTimeout(1_000);
    }
  }
}

async function openLive(
  browser: Browser,
  baseURL: string | undefined,
  view: (typeof VIEWS)[number],
) {
  const context = await browser.newContext(viewOptions(baseURL, view));
  const page = await context.newPage();
  await page.goto("/");
  await page.addStyleTag({ content: HIDE_BADGE });
  await page.locator("[data-events]").waitFor();
  return { context, page };
}

for (const view of VIEWS) {
  test(`${view.name}: the context runs as the device does: ${view.touch ? "touch emulation and the device's user agent" : "a pointer and no touch"}, in every engine`, async ({
    browser,
    baseURL,
  }) => {
    const context = await browser.newContext(viewOptions(baseURL, view));
    const page = await context.newPage();
    await page.goto("/", { waitUntil: "commit" });
    await page.waitForLoadState("domcontentloaded");
    // WebKit reports no touch points under emulation, so the touch events and the coarse pointer stand for it
    const device = await page.evaluate(() => ({
      touchEvents: "ontouchstart" in window,
      coarse: window.matchMedia("(pointer: coarse)").matches,
      userAgent: navigator.userAgent,
      width: window.innerWidth,
    }));
    expect(device.width).toBe(view.width);
    if (view.touch) {
      expect(device.touchEvents, "touch events").toBe(true);
      expect(device.coarse, "coarse pointer").toBe(true);
      expect(device.userAgent).toContain(
        view.width === 390 ? "iPhone" : "iPad",
      );
    } else {
      expect(device.touchEvents, "touch events").toBe(false);
      expect(device.coarse, "coarse pointer").toBe(false);
      expect(device.userAgent).not.toMatch(/iPad|iPhone/);
    }
    await context.close();
  });

  test.describe(`${view.name}`, () => {
    test("with scripts off every video tag of the server HTML hides the engine's controls", async ({
      browser,
      baseURL,
    }) => {
      const context = await browser.newContext(
        viewOptions(baseURL, view, { javaScriptEnabled: false }),
      );
      const page = await context.newPage();
      const response = await page.goto("/", { waitUntil: "load" });
      const tags = videoTags(await response!.text());
      expect(tags.length, "video tags read").toBeGreaterThan(0);
      for (const tag of tags) {
        expect(tag, tag).toMatch(/class="[^"]*\bno-native-controls\b/);
        expect(tag, tag).not.toMatch(/\scontrols(\s|=|>)/);
      }
      expect(findings(await audit(page))).toEqual([]);
      await context.close();
    });

    test("in the gap before hydration no video shows a native control", async ({
      browser,
      baseURL,
    }) => {
      const context = await browser.newContext(viewOptions(baseURL, view));
      const page = await context.newPage();
      // hold the scripts back: the page is server HTML only, as before hydration
      await page.route("**/_next/static/**/*.js", async (route) => {
        await new Promise((done) => setTimeout(done, 30_000));
        await route.abort().catch(() => {});
      });
      await page.goto("/", { waitUntil: "commit" });
      await page.locator("#get-the-app").waitFor({ state: "attached" });
      await page.waitForTimeout(800);
      const rows = await audit(page);
      expect(rows.length, "videos read").toBeGreaterThan(0);
      expect(findings(rows)).toEqual([]);
      await context.close();
    });

    test("once every walk is live no video shows a native control", async ({
      browser,
      baseURL,
    }) => {
      test.setTimeout(3 * 60_000);
      const { context, page } = await openLive(browser, baseURL, view);
      // the active show and its neighbours hold a walk: each show is scrolled to and read in turn
      const all: string[] = [];
      for (const id of SHOWS) {
        await drawShow(page, id);
        const rows = await audit(page);
        // the hero film and the open show's walk
        expect(rows.length, `videos read at ${id}`).toBeGreaterThanOrEqual(2);
        all.push(...findings(rows));
      }
      expect(all).toEqual([]);
      await context.close();
    });

    test("the check can fail: a walk with controls, or without the class, is seen", async ({
      browser,
      baseURL,
    }) => {
      test.setTimeout(3 * 60_000);
      const { context, page } = await openLive(browser, baseURL, view);
      // WebKit on Linux can drop the walk after it was drawn (the page then shows its still): the check is made again on a fresh walk
      const check = async () => {
        await drawShow(page, FIRST);
        await page.evaluate((first) => {
          const v = document.querySelector<HTMLVideoElement>(
            `[data-event="${first}"] video`,
          )!;
          v.controls = true;
          v.classList.remove("no-native-controls");
        }, FIRST);
        const rows = findings(await audit(page));
        expect(rows.some((r) => r.includes("has the controls attribute"))).toBe(
          true,
        );
        expect(rows.some((r) => r.includes("lacks no-native-controls"))).toBe(
          true,
        );
        // and where the engine draws a bar for a video that asks for one, the pixels differ
        const clip = await page.evaluate((first) => {
          const r = document
            .querySelector(`[data-event="${first}"] video`)!
            .getBoundingClientRect();
          return {
            x: Math.max(0, Math.floor(r.x)),
            y: Math.max(0, Math.floor(r.y)),
            width: Math.floor(Math.min(r.width, innerWidth - Math.max(0, r.x))),
            height: Math.floor(
              Math.min(r.height, innerHeight - Math.max(0, r.y)),
            ),
          };
        }, FIRST);
        const shot = async () =>
          sharp(await page.screenshot({ type: "png", clip }))
            .removeAlpha()
            .raw()
            .toBuffer();
        await page.evaluate((first) => {
          document.querySelector<HTMLVideoElement>(
            `[data-event="${first}"] video`,
          )!.controls = false;
        }, FIRST);
        await page.waitForTimeout(300);
        const without = await shot();
        await page.evaluate((first) => {
          document.querySelector<HTMLVideoElement>(
            `[data-event="${first}"] video`,
          )!.controls = true;
        }, FIRST);
        await page.waitForTimeout(600);
        const withBar = await shot();
        let differing = 0;
        for (let i = 0; i < without.length; i += 3)
          if (
            Math.max(
              Math.abs(without[i] - withBar[i]),
              Math.abs(without[i + 1] - withBar[i + 1]),
              Math.abs(without[i + 2] - withBar[i + 2]),
            ) > 8
          )
            differing += 1;
        expect(differing, "pixels the control bar adds").toBeGreaterThan(200);
      };
      for (let attempt = 0; ; attempt++) {
        try {
          await check();
          break;
        } catch (error) {
          const dropped = /null is not an object|of null|is null/.test(
            String(error),
          );
          if (!dropped || attempt >= 3) throw error;
          await scrollToShow(page, SHOWS[3]);
          await page.waitForTimeout(1_000);
        }
      }
      await context.close();
    });
  });
}

const NATIVE_SELECTOR =
  'select, datalist, option, input[type="date"], input[type="time"], input[type="datetime-local"], input[type="month"], input[type="week"]';
const NATIVE_IN_HTML =
  /<(select|datalist|option)\b|<input[^>]*\btype=["']?(date|time|datetime-local|month|week)\b/i;

for (const view of VIEWS) {
  test(`${view.name}: the home page draws no native select, datalist, date, time or date-time control, with scripts on, in the gap before hydration and with scripts off`, async ({
    browser,
    baseURL,
  }) => {
    // scripts off: the server HTML as the browser parses it, and as text
    const off = await browser.newContext(
      viewOptions(baseURL, view, { javaScriptEnabled: false }),
    );
    const offPage = await off.newPage();
    const response = await offPage.goto("/", { waitUntil: "load" });
    const html = await response!.text();
    expect(html, "native control in the server HTML").not.toMatch(
      NATIVE_IN_HTML,
    );
    expect(await offPage.locator(NATIVE_SELECTOR).count()).toBe(0);
    await off.close();

    // scripts held back: the same server HTML before hydration
    const gap = await browser.newContext(viewOptions(baseURL, view));
    const gapPage = await gap.newPage();
    await gapPage.route("**/_next/static/**/*.js", async (route) => {
      await new Promise((done) => setTimeout(done, 30_000));
      await route.abort().catch(() => {});
    });
    await gapPage.goto("/", { waitUntil: "commit" });
    await gapPage.locator("#get-the-app").waitFor({ state: "attached" });
    await gapPage.waitForTimeout(800);
    expect(await gapPage.locator(NATIVE_SELECTOR).count()).toBe(0);
    await gap.close();

    // after hydration
    const on = await browser.newContext(viewOptions(baseURL, view));
    const page = await on.newPage();
    await page.goto("/");
    await page.locator("[data-events]").waitFor();
    await page.waitForLoadState("networkidle");
    await page.waitForTimeout(500);
    expect(
      await page.locator(NATIVE_SELECTOR).count(),
      "native controls on the page",
    ).toBe(0);
    await on.close();
  });
}
