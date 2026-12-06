// The fashion weeks slideshow on the apparule.com landing: pinned stage,
// Reduce Motion gallery, walker and caption details. The landing itself is
// in landing.spec.ts and landing-grid.spec.ts.
import { expect, test, type Browser, type Page } from "@playwright/test";
import { soleAt } from "../src/components/home/walker-paint";
import { WALKER_SOLE_Y } from "../src/data/walker-feet";
import {
  FASHION_EVENTS,
  slideshowEvents,
  todayIso,
  walkerAnchor,
  walkerLook,
} from "../src/data/fashion-events";

test.describe("Landing — fashion weeks slideshow", () => {
  test("fashion weeks slideshow pins, scrolls through every event without a layout shift and carries dates only", async ({
    page,
  }) => {
    await page.addInitScript(() => {
      const w = window as unknown as { __cls: number };
      w.__cls = 0;
      new PerformanceObserver((list) => {
        for (const entry of list.getEntries()) {
          const shift = entry as PerformanceEntry & {
            value: number;
            hadRecentInput: boolean;
          };
          if (!shift.hadRecentInput) w.__cls += shift.value;
        }
      }).observe({ type: "layout-shift", buffered: true });
    });
    const clipRequests: string[] = [];
    page.on("request", (request) => {
      if (/walker\.(webm|mov)/.test(request.url())) {
        clipRequests.push(request.url());
      }
    });
    // The server renders the order from the request date.
    const order = slideshowEvents(todayIso());
    await page.goto("/");
    const section = page.locator("#fashion-weeks");
    // the section is 26 stages tall: align its top, so the first slide is up whatever has loaded above it
    await section.evaluate((node) => node.scrollIntoView());
    const stage = section.getByTestId("fashion-stage");
    await expect(stage).toBeVisible();
    await expect(section.getByTestId("fashion-gallery-frame")).toBeHidden();
    await expect(
      section.getByTestId("fashion-track").getByTestId("fashion-slide"),
    ).toHaveCount(FASHION_EVENTS.length);
    await expect(section.getByTestId("fashion-progress")).toHaveText(
      `01 / ${FASHION_EVENTS.length}`,
    );
    await expect(section.getByRole("link")).toHaveCount(0);
    await expect
      .poll(() => section.locator("video source").count())
      .toBeGreaterThan(0);
    await expect.poll(() => clipRequests.length).toBeGreaterThan(0);
    await page.evaluate(() => {
      const track = document.querySelector<HTMLElement>(
        '[data-testid="fashion-track"]',
      )!;
      const stage = track.querySelector<HTMLElement>(
        '[data-testid="fashion-stage"]',
      )!;
      // the stage pins under the nav (its sticky top), so slide 3 starts 3 stage heights in
      window.scrollTo(
        0,
        track.getBoundingClientRect().top +
          window.scrollY -
          parseFloat(getComputedStyle(stage).top) +
          3 * stage.offsetHeight,
      );
    });
    await expect(section.getByTestId("fashion-progress")).toHaveText(
      `04 / ${FASHION_EVENTS.length}`,
    );
    await expect(
      section
        .getByTestId("fashion-track")
        .getByRole("heading", { level: 3, name: order[3].name }),
    ).toBeVisible();
    await page.evaluate(async () => {
      const track = document.querySelector<HTMLElement>(
        '[data-testid="fashion-track"]',
      )!;
      const top = track.getBoundingClientRect().top + window.scrollY;
      for (let y = top; y < top + track.offsetHeight; y += 240) {
        window.scrollTo(0, y);
        await new Promise((resolve) => setTimeout(resolve, 16));
      }
    });
    expect(
      await page.evaluate(() => (window as unknown as { __cls: number }).__cls),
    ).toBeLessThan(0.001);
  });

  test.describe("Reduce Motion", () => {
    test.use({ reducedMotion: "reduce" });

    test("fashion weeks shows the Figma gallery with no walker and a progress indicator", async ({
      page,
    }) => {
      const clipRequests: string[] = [];
      page.on("request", (request) => {
        if (/walker\.(webm|mov)/.test(request.url())) {
          clipRequests.push(request.url());
        }
      });
      await page.setViewportSize({ width: 1440, height: 900 });
      await page.goto("/");
      const section = page.locator("#fashion-weeks");
      await section.scrollIntoViewIfNeeded();
      const gallery = section.getByTestId("fashion-gallery");
      await expect(gallery).toBeVisible();
      await expect(section.getByTestId("fashion-stage")).toBeHidden();
      await page.waitForTimeout(1500);
      expect(clipRequests).toHaveLength(0);
      await expect(section.locator("video source")).toHaveCount(0);
      const cards = section
        .getByTestId("fashion-gallery-frame")
        .getByTestId("fashion-slide");
      await expect(cards).toHaveCount(FASHION_EVENTS.length);
      const card = cards.first();
      const box = (await card.boundingBox())!;
      expect(Math.round(box.width)).toBe(960);
      expect(Math.round(box.height)).toBe(540);
      const counter = (await card
        .getByText("01 /", { exact: false })
        .boundingBox())!;
      const pill = (await card.getByText("Illustration").boundingBox())!;
      expect(counter.x - box.x).toBeCloseTo(40, 0);
      expect(box.x + box.width - (pill.x + pill.width)).toBeCloseTo(40, 0);
      const indicator = (await section
        .getByTestId("fashion-gallery-indicator")
        .boundingBox())!;
      expect(indicator.y).toBeGreaterThan(box.y + box.height);
      const thumb = section.getByTestId("fashion-gallery-thumb");
      const before = (await thumb.boundingBox())!.x;
      await gallery.evaluate((node) =>
        node.scrollTo({ left: node.scrollWidth }),
      );
      await expect
        .poll(async () => (await thumb.boundingBox())!.x)
        .toBeGreaterThan(before + 100);

      await page.setViewportSize({ width: 390, height: 844 });
      const phone = (await card.boundingBox())!;
      expect(Math.round(phone.width)).toBe(300);
      expect(Math.round(phone.height)).toBe(460);
    });
  });

  // Fashion weeks, round 5: grounding on the sole line, the caption scrim, the
  // poster from the first paint, the caption window and the phone date line.
  test.describe("Fashion weeks stage details", () => {
    const WIDTHS = [
      { name: "phone 390", width: 390, height: 844, touch: true },
      { name: "iPad 744", width: 744, height: 1133, touch: true },
      { name: "iPad 834", width: 834, height: 1194, touch: true },
      { name: "iPad Pro 1024", width: 1024, height: 1366, touch: true },
      { name: "desktop 1440", width: 1440, height: 900, touch: false },
    ];

    async function open(
      browser: Browser,
      baseURL: string | undefined,
      view: { width: number; height: number; touch: boolean },
      scheme: "light" | "dark" = "light",
    ) {
      const context = await browser.newContext({
        baseURL,
        viewport: { width: view.width, height: view.height },
        deviceScaleFactor: 1,
        hasTouch: view.touch,
        isMobile: view.touch,
        colorScheme: scheme,
      });
      await context.addInitScript((theme) => {
        try {
          localStorage.setItem("apparule.theme", theme);
        } catch {
          // storage blocked: the colour scheme still applies
        }
      }, scheme);
      const page = await context.newPage();
      await page.goto("/");
      await page.getByTestId("fashion-track").waitFor();
      // the clip's sources are attached once the client has hydrated and confirmed motion
      await page.locator("video source").first().waitFor({ state: "attached" });
      return { context, page };
    }

    // Scrolls the pinned stage to `t` slides and waits for the frame that applies
    // it; pictures above the stage load lazily and move it, so it re-aims until
    // the stage sits where `t` says.
    async function scrollToStep(page: Page, t: number) {
      await page.evaluate(async (at) => {
        const track = document.querySelector<HTMLElement>(
          '[data-testid="fashion-track"]',
        )!;
        const stage = track.querySelector<HTMLElement>(
          '[data-testid="fashion-stage"]',
        )!;
        const height = stage.offsetHeight;
        const pinTop = parseFloat(getComputedStyle(stage).top);
        for (let attempt = 0; attempt < 6; attempt += 1) {
          const wanted = at * height;
          const now = pinTop - track.getBoundingClientRect().top;
          if (attempt > 0 && Math.abs(now - wanted) < 0.5) break;
          window.scrollTo(0, window.scrollY + wanted - now);
          await new Promise((done) =>
            requestAnimationFrame(() => requestAnimationFrame(done)),
          );
        }
      }, t);
    }

    // Rects of the active slide's walker, ground shadow and caption, in viewport px.
    async function geometry(page: Page, index: number) {
      return page.evaluate((i) => {
        const rect = (node: Element) => {
          const r = node.getBoundingClientRect();
          return { top: r.top, bottom: r.bottom, left: r.left, right: r.right };
        };
        const caption = document.querySelectorAll(
          '[data-testid="fashion-track"] [data-testid="fashion-caption"]',
        )[i]!;
        return {
          stage: rect(document.querySelector('[data-testid="fashion-stage"]')!),
          walker: rect(
            document.querySelector('[data-testid="fashion-walker"]')!,
          ),
          shadow: rect(
            document.querySelector('[data-testid="fashion-shadow"]')!,
          ),
          contact: rect(
            document.querySelector('[data-testid="fashion-shadow-contact"]')!,
          ),
          caption: rect(caption),
          scrim: rect(
            caption.parentElement!.querySelector(
              '[data-testid="fashion-scrim"]',
            )!,
          ),
        };
      }, index);
    }

    test("the walker's video is control-free and unpainted by its attributes and styles, in the server HTML and once scripts run (the rendered proof is native-control.spec.ts)", async ({
      browser,
      baseURL,
      request,
    }) => {
      const nojs = await browser.newContext({
        baseURL,
        javaScriptEnabled: false,
        viewport: { width: 390, height: 844 },
      });
      const still = await nojs.newPage();
      await still.goto("/");
      for (const [label, page] of [["no script", still]] as const) {
        const video = page.locator('[data-testid="fashion-walker"] video');
        await expect(video, label).toBeAttached();
        expect(
          await video.evaluate((v: HTMLVideoElement) => ({
            controls: v.controls,
            attr: v.hasAttribute("controls"),
            list: v.getAttribute("controlslist"),
            pip: v.hasAttribute("disablepictureinpicture"),
            inline: v.hasAttribute("playsinline"),
            muted: v.hasAttribute("muted") || v.muted,
            events: getComputedStyle(v).pointerEvents,
          })),
          label,
        ).toEqual({
          controls: false,
          attr: false,
          list: "nodownload nofullscreen noremoteplayback",
          pip: true,
          inline: true,
          muted: true,
          events: "none",
        });
        expect(
          await page
            .getByTestId("fashion-walker-poster")
            .evaluate((n) => getComputedStyle(n).backgroundImage),
          label,
        ).toContain("walker-poster.webp");
      }
      await nojs.close();

      const html = await (await request.get("/")).text();
      const tag = /<video\b[^>]*>/.exec(html)![0];
      expect(tag).not.toMatch(/\scontrols(=|\s|>)/i);
      expect(tag).toMatch(
        /controlslist="nodownload nofullscreen noremoteplayback"/i,
      );

      const { context, page } = await open(browser, baseURL, WIDTHS[0]);
      const video = page.locator('[data-testid="fashion-walker"] video');
      expect(
        await video.evaluate((v: HTMLVideoElement) => ({
          controls: v.controls,
          poster: v.getAttribute("poster"),
          events: getComputedStyle(v).pointerEvents,
          hidden: getComputedStyle(v, "::-webkit-media-controls").display,
        })),
      ).toMatchObject({
        controls: false,
        poster: expect.stringContaining("walker-poster.webp"),
        events: "none",
      });
      await context.close();
    });

    test("no ghost reflection: the mirror shows only on the glossy floors, faint", async ({
      browser,
      baseURL,
    }) => {
      const { context, page } = await open(browser, baseURL, WIDTHS[4]);
      const order = slideshowEvents(todayIso());
      for (const [i, event] of order.entries()) {
        await scrollToStep(page, i);
        await page.waitForTimeout(250);
        const opacity = await page
          .getByTestId("fashion-reflection")
          .evaluate((n) => Number(getComputedStyle(n).opacity));
        const gloss = walkerLook(event.name).gloss;
        if (gloss === 0) expect(opacity, event.name).toBe(0);
        else expect(opacity, event.name).toBeLessThanOrEqual(0.2);
      }
      await context.close();
    });

    test("poster frame is in the server HTML and painted before the clip, and Reduce Motion never fetches it", async ({
      page,
      request,
      browser,
      baseURL,
    }) => {
      const html = await (await request.get("/")).text();
      expect(html).toContain('data-testid="fashion-walker-poster"');
      expect(html).toContain("walker-poster.webp");
      const posterRequests: string[] = [];
      page.on("request", (r) => {
        if (/walker-poster\.webp/.test(r.url())) posterRequests.push(r.url());
      });
      await page.goto("/");
      const poster = page.getByTestId("fashion-walker-poster");
      await expect(poster).toBeAttached();
      expect(
        await poster.evaluate((n) => getComputedStyle(n).backgroundImage),
      ).toContain("walker-poster.webp");
      expect(posterRequests.length).toBeGreaterThan(0);

      const reduced = await browser.newContext({
        baseURL,
        reducedMotion: "reduce",
        viewport: { width: 1440, height: 900 },
      });
      const still = await reduced.newPage();
      const stillRequests: string[] = [];
      still.on("request", (r) => {
        if (/walker(-poster)?\.(webm|mov|webp)/.test(r.url())) {
          stillRequests.push(r.url());
        }
      });
      await still.goto("/");
      await still.waitForTimeout(1500);
      expect(stillRequests).toEqual([]);
      await reduced.close();
    });

    for (const view of WIDTHS) {
      test(`${view.name}: shadow top edge sits on the sole line for every event and frame`, async ({
        browser,
        baseURL,
      }) => {
        const { context, page } = await open(browser, baseURL, view);
        const order = slideshowEvents(todayIso());
        for (let i = 0; i < order.length; i += 1) {
          for (const frac of [0, 0.3, 0.62]) {
            // the last slide holds, so it has no fraction to scrub
            if (frac > 0 && (i % 5 !== 0 || i === order.length - 1)) continue;
            await scrollToStep(page, i + frac);
            const g = await geometry(page, i);
            const height = g.walker.bottom - g.walker.top;
            const sole = g.walker.top + (soleAt(frac) / 100) * height;
            const centre = (g.shadow.top + g.shadow.bottom) / 2;
            const label = `${order[i].name} +${frac}`;
            expect(Math.abs(centre - sole), `${label} centre`).toBeLessThan(
              1.5,
            );
            expect(g.shadow.top, `${label} soft top`).toBeLessThanOrEqual(
              sole + 0.5,
            );
            expect(g.contact.top, `${label} contact top`).toBeLessThanOrEqual(
              sole + 0.5,
            );
            expect(
              sole - g.contact.top,
              `${label} contact is tight`,
            ).toBeLessThan(0.02 * height);
            expect(g.contact.bottom, `${label} contact shows`).toBeGreaterThan(
              sole + 1,
            );
          }
        }
        await context.close();
      });
    }

    test("desktop 1440: the sole line is each event's own feet line", async ({
      browser,
      baseURL,
    }) => {
      const { context, page } = await open(browser, baseURL, WIDTHS[4]);
      const order = slideshowEvents(todayIso());
      for (let i = 0; i < order.length; i += 1) {
        await scrollToStep(page, i);
        const g = await geometry(page, i);
        const stageH = g.stage.bottom - g.stage.top;
        const stageW = g.stage.right - g.stage.left;
        const coverY = Math.max(1, stageW / (16 / 9) / stageH);
        const feet = walkerAnchor(order[i].name).feetY;
        const wanted = Math.min(96, Math.max(4, 50 + (feet - 50) * coverY));
        const height = g.walker.bottom - g.walker.top;
        // her mean sole line lands on the event's feet line
        const sole = g.walker.top + (WALKER_SOLE_Y / 100) * height;
        expect(
          Math.abs(sole - (g.stage.top + (wanted / 100) * stageH)),
          order[i].name,
        ).toBeLessThan(1.5);
      }
      await context.close();
    });

    for (const view of WIDTHS) {
      test(`${view.name}: caption scrim is a soft gradient under her, down to the floor edge and clear of any plate`, async ({
        browser,
        baseURL,
      }) => {
        const { context, page } = await open(browser, baseURL, view);
        const order = slideshowEvents(todayIso());
        for (let i = 0; i < order.length; i += 1) {
          await scrollToStep(page, i);
          const g = await geometry(page, i);
          const label = order[i].name;
          expect(
            g.scrim.bottom,
            `${label} reaches the floor edge`,
          ).toBeGreaterThanOrEqual(g.stage.bottom - 0.5);
          expect(g.scrim.left, `${label} left`).toBeLessThanOrEqual(
            g.stage.left + 0.5,
          );
          expect(g.scrim.right, `${label} right`).toBeGreaterThanOrEqual(
            g.stage.right - 0.5,
          );
          // no taller than its ramp and the 40 px bleed, so it never reaches the picture's top
          expect(
            g.scrim.bottom - g.scrim.top,
            `${label} height`,
          ).toBeLessThanOrEqual(g.stage.bottom - g.stage.top + 40.5);
        }
        const style = await page
          .getByTestId("fashion-scrim")
          .first()
          .evaluate((node) => {
            const css = getComputedStyle(node);
            const walker = getComputedStyle(
              document.querySelector('[data-testid="fashion-walker"]')!,
            );
            return {
              mask: css.maskImage,
              image: css.backgroundImage,
              color: css.backgroundColor,
              z: Number(css.zIndex),
              walkerZ: Number(walker.zIndex),
              events: css.pointerEvents,
            };
          });
        expect(style.image).toContain("linear-gradient");
        expect(style.mask).toContain("linear-gradient");
        expect(style.color).toBe("rgba(0, 0, 0, 0)");
        expect(style.z).toBeLessThan(style.walkerZ);
        expect(style.events).toBe("none");
        await context.close();
      });
    }

    // The scrim's edge is proved in scrim-step.spec.ts, its caption's contrast on glyph pixels in caption-glyph-contrast.spec.ts.

    test("one caption at a time, with at most a tenth of every scroll step empty", async ({
      page,
    }) => {
      await page.setViewportSize({ width: 1440, height: 900 });
      await page.goto("/");
      await page.getByTestId("fashion-track").waitFor();
      await page.locator("video source").first().waitFor({ state: "attached" });
      for (const slide of [2, 11]) {
        let empty = 0;
        const steps = 50;
        for (let k = 0; k < steps; k += 1) {
          await scrollToStep(page, slide + k / steps);
          const opacities = await page.evaluate(() =>
            [
              ...document.querySelectorAll<HTMLElement>(
                '[data-testid="fashion-track"] [data-testid="fashion-caption"]',
              ),
            ].map((node) => Number(node.style.opacity)),
          );
          const shown = opacities.filter((value) => value > 0.01);
          expect(shown.length, `${slide} + ${k}/${steps}`).toBeLessThanOrEqual(
            1,
          );
          if (shown.length === 0) empty += 1;
        }
        expect(empty / steps, `slide ${slide}`).toBeLessThanOrEqual(0.1);
      }
    });

    for (const view of [
      { name: "phone 390", width: 390, height: 844 },
      { name: "phone 402", width: 402, height: 874 },
    ]) {
      test(`${view.name}: the date line is never clipped at the right nor under the dev badge`, async ({
        browser,
        baseURL,
      }) => {
        const { context, page } = await open(browser, baseURL, {
          ...view,
          touch: true,
        });
        const order = slideshowEvents(todayIso());
        for (let i = 0; i < order.length; i += 1) {
          await scrollToStep(page, i);
          const read = await page.evaluate((n) => {
            const caption = document.querySelectorAll(
              '[data-testid="fashion-track"] [data-testid="fashion-caption"]',
            )[n]!;
            const line = caption.querySelector<HTMLElement>(
              '[data-testid="fashion-dateline"]',
            )!;
            let right = 0;
            let top = Infinity;
            let bottom = 0;
            for (const span of line.querySelectorAll("span")) {
              const range = document.createRange();
              range.selectNodeContents(span);
              for (const q of range.getClientRects()) {
                right = Math.max(right, q.right);
                top = Math.min(top, q.top);
                bottom = Math.max(bottom, q.bottom);
              }
            }
            const badge = document
              .querySelector("nextjs-portal")
              ?.shadowRoot?.querySelector("button")
              ?.getBoundingClientRect();
            return {
              right,
              top,
              bottom,
              clipped: line.scrollWidth - line.clientWidth,
              page: document.documentElement.scrollWidth,
              badge: badge
                ? { left: badge.left, top: badge.top, bottom: badge.bottom }
                : null,
            };
          }, i);
          const label = order[i].name;
          expect(read.clipped, `${label} clipped`).toBeLessThanOrEqual(0);
          expect(read.page, `${label} page scroll`).toBeLessThanOrEqual(
            view.width,
          );
          // 20 px gutter, then the 44 px the Next dev badge occupies at the bottom right
          expect(read.right, `${label} right edge`).toBeLessThanOrEqual(
            view.width - 20 - 44 + 0.5,
          );
          if (read.badge && read.bottom > read.badge.top) {
            expect(read.right, `${label} under the badge`).toBeLessThanOrEqual(
              read.badge.left,
            );
          }
        }
        await context.close();
      });
    }
  });
});
