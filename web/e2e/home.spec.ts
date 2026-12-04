// "Marketing site" journey (design.md §8.4, web-implementation.md §7):
// Part A scroll — every section renders — plus the FAQ accordion, the
// Try Cloud / Sign in CTA handoff into /signin, and the theme toggle.
// Runs in TEST_MODE: the A7b star badge deterministically keeps its
// neutral "Star" label (no third-party fetch in CI).
import { expect, test, type Browser, type Page } from "@playwright/test";
import { soleAt } from "../src/components/home/walker-paint";
import { WALKER_SOLE_Y } from "../src/data/walker-feet";
import {
  FASHION_EVENTS,
  eventSlug,
  slideshowEvents,
  todayIso,
  walkerAnchor,
  walkerLook,
} from "../src/data/fashion-events";

test.describe("Marketing site — home page", () => {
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
    await section.scrollIntoViewIfNeeded();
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
      const stageHeight = track.querySelector<HTMLElement>(
        '[data-testid="fashion-stage"]',
      )!.offsetHeight;
      // the stage pins 64 px under the top, so slide 3 starts 3 stage heights in
      window.scrollTo(
        0,
        track.getBoundingClientRect().top +
          window.scrollY -
          64 +
          3 * stageHeight,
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
        const height = track.querySelector<HTMLElement>(
          '[data-testid="fashion-stage"]',
        )!.offsetHeight;
        for (let attempt = 0; attempt < 6; attempt += 1) {
          const wanted = at * height;
          const now = 64 - track.getBoundingClientRect().top;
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

    test("the walker's video never shows a native control, with scripts off or on", async ({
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

      for (const scheme of ["light", "dark"] as const) {
        test(`${view.name}: the scrim has no visible edge at ${scheme}: no step above 5 levels per 8 px over flat white, nothing left at the top`, async ({
          browser,
          baseURL,
        }) => {
          const { context, page } = await open(browser, baseURL, view, scheme);
          await page.addStyleTag({
            content:
              '[data-testid="fashion-picture"],[data-testid="fashion-walker"],[data-testid="fashion-meta"],[data-testid="fashion-caption"],nextjs-portal{visibility:hidden !important}[data-testid="fashion-stage"]{background:#fff !important}[data-testid="fashion-scrim"]{--scrim-a:0.62 !important}',
          });
          const order = slideshowEvents(todayIso());
          for (const i of [0, 12, order.length - 1]) {
            await scrollToStep(page, i);
            await page.waitForTimeout(200);
            const g = await geometry(page, i);
            const shot = (await page.screenshot({ type: "png" })).toString(
              "base64",
            );
            const out = await page.evaluate(
              async ({ data, stage }) => {
                const blob = await (
                  await fetch(`data:image/png;base64,${data}`)
                ).blob();
                const bitmap = await createImageBitmap(blob);
                const canvas = document.createElement("canvas");
                canvas.width = bitmap.width;
                canvas.height = bitmap.height;
                const ctx = canvas.getContext("2d")!;
                ctx.drawImage(bitmap, 0, 0);
                const px = ctx.getImageData(0, 0, bitmap.width, bitmap.height);
                const lum = (x: number, y: number) => {
                  const k = (y * px.width + x) * 4;
                  return (
                    0.2126 * px.data[k] +
                    0.7152 * px.data[k + 1] +
                    0.0722 * px.data[k + 2]
                  );
                };
                const top = Math.round(stage.top);
                const bottom = Math.round(stage.bottom) - 40;
                const left = Math.round(stage.left);
                const right = Math.round(stage.right);
                let up = 0;
                let across = 0;
                let reads = 0;
                for (const frac of [0.08, 0.3, 0.5]) {
                  const x = Math.round(left + (right - left) * frac);
                  for (let y = top + 8; y < bottom; y++) {
                    up = Math.max(up, Math.abs(lum(x, y) - lum(x, y - 8)));
                    reads += 1;
                  }
                }
                for (const rise of [60, 120, 40]) {
                  const y = Math.round(stage.bottom) - rise;
                  for (let x = left + 8; x < right - 8; x++) {
                    across = Math.max(
                      across,
                      Math.abs(lum(x, y) - lum(x - 8, y)),
                    );
                    reads += 1;
                  }
                }
                return { up, across, reads, topLum: lum(left + 30, top + 2) };
              },
              { data: shot, stage: g.stage },
            );
            const label = `${order[i].name} ${view.name} ${scheme}`;
            expect(out.reads, label).toBeGreaterThan(1000);
            expect(out.up, `${label} up`).toBeLessThanOrEqual(5);
            expect(out.across, `${label} across`).toBeLessThanOrEqual(5);
            expect(out.topLum, `${label} top`).toBeGreaterThanOrEqual(254);
          }
          await context.close();
        });
      }
    }

    for (const scheme of ["light", "dark"] as const) {
      test(`white text holds 4.5 to 1 on the worst 2% of pixels for all 26 events, ${scheme}`, async ({
        browser,
        baseURL,
      }) => {
        test.setTimeout(900_000);
        for (const view of WIDTHS) {
          const { context, page } = await open(browser, baseURL, view, scheme);
          const order = slideshowEvents(todayIso());
          for (const [i, event] of order.entries()) {
            const slug = eventSlug(event.name);
            await scrollToStep(page, i);
            await page.waitForFunction((n) => {
              const img = document.querySelectorAll<HTMLImageElement>(
                '[data-testid="fashion-track"] [data-testid="fashion-picture"] img',
              )[n];
              return !!img && img.complete && img.naturalWidth > 0;
            }, i);
            await page.waitForTimeout(300);
            const rects = await page.evaluate((n) => {
              const caption = document.querySelectorAll(
                '[data-testid="fashion-track"] [data-testid="fashion-caption"]',
              )[n]!;
              const out: {
                x: number;
                y: number;
                w: number;
                h: number;
                a: number;
              }[] = [];
              for (const el of caption.querySelectorAll(
                'h3, [data-testid="fashion-dateline"] > span',
              )) {
                const range = document.createRange();
                range.selectNodeContents(el);
                for (const q of range.getClientRects()) {
                  out.push({
                    x: q.left,
                    y: q.top,
                    w: q.width,
                    h: q.height,
                    a: el.tagName === "H3" ? 1 : 0.88,
                  });
                }
              }
              return out;
            }, i);
            const withText = (await page.screenshot({ type: "png" })).toString(
              "base64",
            );
            const hide = await page.addStyleTag({
              content:
                '[data-testid="fashion-caption"] h3,[data-testid="fashion-dateline"]{visibility:hidden !important}',
            });
            const without = (await page.screenshot({ type: "png" })).toString(
              "base64",
            );
            await hide.evaluate((node) => (node as HTMLElement).remove());
            const worst = await page.evaluate(
              async ({ a, b, boxes }) => {
                const decode = async (data: string) => {
                  const blob = await (
                    await fetch(`data:image/png;base64,${data}`)
                  ).blob();
                  const bitmap = await createImageBitmap(blob);
                  const canvas = document.createElement("canvas");
                  canvas.width = bitmap.width;
                  canvas.height = bitmap.height;
                  const ctx = canvas.getContext("2d")!;
                  ctx.drawImage(bitmap, 0, 0);
                  return ctx.getImageData(0, 0, bitmap.width, bitmap.height);
                };
                const [shown, clear] = [await decode(a), await decode(b)];
                const lum = (r: number, g: number, bl: number) => {
                  const f = (v: number) => {
                    const c = v / 255;
                    return c <= 0.03928
                      ? c / 12.92
                      : ((c + 0.055) / 1.055) ** 2.4;
                  };
                  return 0.2126 * f(r) + 0.7152 * f(g) + 0.0722 * f(bl);
                };
                const ratios: number[] = [];
                const names: number[] = [];
                for (const box of boxes) {
                  for (
                    let y = Math.max(0, Math.floor(box.y));
                    y < Math.min(clear.height, Math.ceil(box.y + box.h));
                    y++
                  ) {
                    for (
                      let x = Math.max(0, Math.floor(box.x));
                      x < Math.min(clear.width, Math.ceil(box.x + box.w));
                      x++
                    ) {
                      const k = (y * clear.width + x) * 4;
                      const diff = Math.max(
                        Math.abs(shown.data[k] - clear.data[k]),
                        Math.abs(shown.data[k + 1] - clear.data[k + 1]),
                        Math.abs(shown.data[k + 2] - clear.data[k + 2]),
                      );
                      if (diff < 40) continue;
                      const [r, g, bl] = [
                        clear.data[k],
                        clear.data[k + 1],
                        clear.data[k + 2],
                      ];
                      const white = (v: number) =>
                        255 * box.a + v * (1 - box.a);
                      const ratio =
                        (lum(white(r), white(g), white(bl)) + 0.05) /
                        (lum(r, g, bl) + 0.05);
                      ratios.push(ratio);
                      if (box.a === 1) names.push(ratio);
                    }
                  }
                }
                ratios.sort((p, q) => p - q);
                names.sort((p, q) => p - q);
                return {
                  pixels: ratios.length,
                  worst: ratios[Math.floor(ratios.length * 0.02)],
                  nameWorst: names[Math.floor(names.length * 0.02)],
                  namePixels: names.length,
                };
              },
              { a: withText, b: without, boxes: rects },
            );
            expect(
              worst.pixels,
              `${slug} ${view.name} text pixels`,
            ).toBeGreaterThan(300);
            expect(
              worst.namePixels,
              `${slug} ${view.name} name pixels`,
            ).toBeGreaterThan(100);
            expect(
              worst.nameWorst,
              `${slug} ${view.name} ${scheme} name`,
            ).toBeGreaterThanOrEqual(4.5);
            expect(
              worst.worst,
              `${slug} ${view.name} ${scheme}`,
            ).toBeGreaterThanOrEqual(4.5);
          }
          await context.close();
        }
      });
    }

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

  test("all Part A sections render top to bottom", async ({ page }) => {
    await page.goto("/");

    // A2 hero
    await expect(
      page.getByRole("heading", { name: "Two photos. A perfect fit." }),
    ).toBeVisible();
    await expect(page.getByTestId("hero-phone")).toBeVisible();

    // A1 nav — GitHub renders as the compact star badge, neutral in
    // TEST_MODE (accuracy standard); A7b carries its own badge
    await expect(page.getByTestId("star-badge")).toContainText("Star");
    await expect(page.getByTestId("dev-star-badge")).toContainText("Star");

    // A3 stat band — the honest product claims
    await expect(page.getByText("±0.8 in", { exact: true })).toBeVisible();
    await expect(page.getByText("2 photos", { exact: true })).toBeVisible();
    await expect(page.getByText("30 days")).toBeVisible();

    // A4 walkthrough
    await expect(
      page.getByRole("heading", { name: "How it works" }),
    ).toBeVisible();
    await expect(page.getByTestId("walkthrough-rail")).toBeVisible();

    // A4b deep-dives
    await expect(
      page.getByRole("heading", { name: "Built around your measurements" }),
    ).toBeVisible();
    expect(await page.getByTestId("deep-dive-panel").count()).toBe(4);

    // A5 SMPL
    await expect(
      page.getByRole("heading", { name: "AI-assisted body modeling" }),
    ).toBeVisible();

    // A6 designers
    await expect(
      page.getByRole("heading", {
        name: "Post outfits, get commissioned, get paid",
      }),
    ).toBeVisible();

    // Fashion Weeks and Runways (C46): pinned picture slideshow
    await expect(
      page.getByRole("heading", { name: "Fashion Weeks and Runways" }),
    ).toBeAttached();
    expect(
      await page
        .getByTestId("fashion-track")
        .getByTestId("fashion-slide")
        .count(),
    ).toBe(FASHION_EVENTS.length);

    // A7b developers
    await expect(
      page.getByRole("heading", {
        name: "For developers — hack on the interesting parts",
      }),
    ).toBeVisible();
    expect(await page.getByTestId("dev-topic-card").count()).toBe(3);

    // A7c self-host (tabbed, Figma 415:2) + A7 architecture diagram
    await expect(
      page.getByRole("heading", { name: "Self-host — own your data" }),
    ).toBeVisible();
    await expect(
      page.getByText("cd apparule && docker compose up --build -d"),
    ).toBeVisible();
    await expect(page.getByRole("tab", { name: "Helm" })).toBeVisible();
    await expect(page.getByTestId("architecture-diagram")).toBeVisible();

    // A9 comparison
    await expect(
      page.getByRole("heading", { name: "Cloud or self-host — same product" }),
    ).toBeVisible();
    await expect(
      page.getByRole("button", { name: "Start on Cloud" }),
    ).toBeVisible();

    // A9b FAQ
    await expect(
      page.getByRole("heading", { name: "Frequently asked" }),
    ).toBeVisible();

    // A8 community
    await expect(page.getByText("Join the apparule Discord")).toBeVisible();

    // A9c final CTA band
    await expect(
      page.getByRole("heading", {
        name: "Get measured once. Dress like it was always made for you.",
      }),
    ).toBeVisible();
    await expect(
      page.getByText("Open-source · MIT licensed · Self-host in one line"),
    ).toBeVisible();

    // A10 footer
    await expect(page.getByRole("contentinfo")).toBeVisible();
    await expect(
      page
        .getByRole("contentinfo")
        .getByRole("link", { name: "Privacy", exact: true }),
    ).toBeVisible();
  });

  test("FAQ accordion: first row open, one open at a time, deep-linkable", async ({
    page,
  }) => {
    await page.goto("/");
    const first = page.getByRole("button", {
      name: "How accurate are camera measurements?",
    });
    const second = page.getByRole("button", {
      name: "What happens to my photos?",
    });

    await expect(first).toHaveAttribute("aria-expanded", "true");
    await expect(second).toHaveAttribute("aria-expanded", "false");

    await second.click();
    await expect(second).toHaveAttribute("aria-expanded", "true");
    await expect(first).toHaveAttribute("aria-expanded", "false");
    await expect(page.getByText(/auto-deleted within 30 days/)).toBeVisible();

    // deep link opens the linked row
    await page.goto("/#faq-5");
    await expect(
      page.getByRole("button", { name: "What license is Apparule under?" }),
    ).toHaveAttribute("aria-expanded", "true");
  });

  test("Try Cloud CTA hands off to /signin", async ({ page }) => {
    await page.goto("/");
    // Parity canon: the nav CTA is Sign in — Try Cloud hands off from the
    // hero (and A9c/comparison) instead.
    await page.getByRole("button", { name: "Try Cloud" }).first().click();
    await page.waitForURL("**/signin");
    await expect(
      page.getByRole("button", { name: /continue with google/i }),
    ).toBeVisible();
  });

  test("Sign in link lands on /signin", async ({ page }) => {
    await page.goto("/");
    await page.getByRole("link", { name: "Sign in" }).click();
    await page.waitForURL("**/signin");
  });

  test("hero Self Host CTA scrolls to the self-host section", async ({
    page,
  }) => {
    await page.goto("/");
    await page.getByRole("button", { name: "Self Host" }).first().click();
    await expect(
      page.getByRole("heading", { name: "Self-host — own your data" }),
    ).toBeInViewport();
  });

  // A7c tabbed snippet (Figma 415:2): tab switch is instant with no layout
  // shift, copy targets the ACTIVE tab's full two-line block, and the
  // section fits the 1440/390 container canons.
  test("self-host tabs — helm copy lands the full block on the clipboard", async ({
    page,
    context,
  }) => {
    await context.grantPermissions(["clipboard-read", "clipboard-write"]);
    await page.setViewportSize({ width: 1440, height: 900 });
    await page.goto("/");
    const section = page.locator("#self-host");
    await section.scrollIntoViewIfNeeded();
    const block = page.getByTestId("selfhost-snippet");
    const tablist = block.getByRole("tablist", { name: "Install method" });
    await expect(tablist).toBeVisible();

    const before = await block.boundingBox();
    await tablist.getByRole("tab", { name: "Helm" }).click();
    await expect(
      block.getByText("cd apparule && helm install apparule deploy/helm"),
    ).toBeVisible();
    // no layout shift — the mirrored two-line block keeps its box
    const after = await block.boundingBox();
    expect(after!.height).toBe(before!.height);
    expect(after!.width).toBe(before!.width);

    await block.getByRole("button", { name: "Copy commands" }).click();
    await expect(block.getByTestId("copied-check")).toBeVisible();
    const clip = await page.evaluate(() => navigator.clipboard.readText());
    expect(clip).toBe(
      "git clone https://github.com/cuesoftinc/apparule\ncd apparule && helm install apparule deploy/helm",
    );

    // 390 canon: the block stays inside the viewport, no document overflow
    await page.setViewportSize({ width: 390, height: 844 });
    await section.scrollIntoViewIfNeeded();
    const mobile = await block.boundingBox();
    expect(mobile!.width).toBeLessThanOrEqual(390);
    const overflow = await page.evaluate(
      () =>
        Math.max(
          document.documentElement.scrollWidth,
          document.body.scrollWidth,
        ) - document.documentElement.clientWidth,
    );
    expect(overflow).toBeLessThanOrEqual(0);
  });
});

// W2.1 live-QA regressions (live-site sweep, design.md container canon
// [Decided 2026-07-19]): one 1080 content column (x 180–1260 at 1440),
// no horizontal overflow, single-landmark semantics, circular avatars.
test.describe("W2.1 live-QA — containers, landmarks, avatars", () => {
  test.use({ viewport: { width: 1440, height: 900 } });

  test("one main / banner nav / footer / h1 per page", async ({ page }) => {
    await page.goto("/");
    expect(await page.locator("main").count()).toBe(1);
    expect(await page.locator("body > div > nav").count()).toBe(1);
    expect(await page.getByRole("contentinfo").count()).toBe(1);
    expect(await page.locator("h1").count()).toBe(1);
  });

  test("every section, the nav and the footer share the 1080 content column", async ({
    page,
  }) => {
    await page.goto("/");
    const edges = await page.evaluate(() => {
      const vw = document.documentElement.clientWidth;
      const measured: { label: string; left: number; right: number }[] = [];
      for (const section of document.querySelectorAll("main > section")) {
        const rect = section.getBoundingClientRect();
        const label = section.getAttribute("aria-labelledby") ?? "section";
        if (rect.width >= vw - 1) {
          // full-bleed band — its inner div carries the column
          const inner = section.firstElementChild!.getBoundingClientRect();
          measured.push({ label, left: inner.x, right: inner.right });
        } else {
          // px-6 sections: content column = box minus the 24px gutters
          measured.push({ label, left: rect.x + 24, right: rect.right - 24 });
        }
      }
      const navInner = document
        .querySelector("body > div > nav > div")!
        .getBoundingClientRect();
      measured.push({ label: "nav", left: navInner.x, right: navInner.right });
      const footInner = document
        .querySelector("footer > div")!
        .getBoundingClientRect();
      measured.push({
        label: "footer",
        left: footInner.x,
        right: footInner.right,
      });
      return measured;
    });
    for (const { label, left, right } of edges) {
      expect(left, `${label} left edge`).toBeGreaterThan(179);
      expect(left, `${label} left edge`).toBeLessThan(181);
      expect(right, `${label} right edge`).toBeGreaterThan(1259);
      expect(right, `${label} right edge`).toBeLessThan(1261);
    }
  });

  test("no horizontal overflow at 1440 and 390", async ({ page }) => {
    for (const width of [1440, 390]) {
      await page.setViewportSize({ width, height: 900 });
      await page.goto("/");
      const overflow = await page.evaluate(() => ({
        doc: document.documentElement.scrollWidth,
        client: document.documentElement.clientWidth,
      }));
      expect(overflow.doc, `scrollWidth at ${width}`).toBe(overflow.client);
      // the walkthrough rail must scroll inside its box, never overflow it
      const rail = page.getByTestId("walkthrough-rail");
      const fits = await rail.evaluate(
        (el) => el.getBoundingClientRect().right <= window.innerWidth,
      );
      expect(fits, `walkthrough rail inside viewport at ${width}`).toBe(true);
    }
  });

  test("avatar photos render as true circles (no lozenges)", async ({
    page,
  }) => {
    await page.goto("/");
    // let the hero demo loop + reveal-on-scroll content mount
    await page.getByTestId("hero-phone").waitFor();
    const ratios = await page.evaluate(() => {
      const out: { src: string; ratio: number }[] = [];
      for (const img of document.querySelectorAll<HTMLImageElement>(
        "[data-ring] img",
      )) {
        const rect = img.getBoundingClientRect();
        if (rect.width === 0) continue;
        out.push({
          src: (img.currentSrc || img.src).split("/").pop() ?? "",
          ratio: rect.width / rect.height,
        });
      }
      return out;
    });
    expect(ratios.length).toBeGreaterThan(0);
    for (const { src, ratio } of ratios) {
      expect(Math.abs(ratio - 1), `avatar ${src} aspect ratio`).toBeLessThan(
        0.05,
      );
    }
  });
});

// System-QA regressions (2026-07-19).
test.describe("system QA regressions", () => {
  test("unknown routes render the branded 404, not the Next.js default", async ({
    page,
  }) => {
    await page.goto("/definitely-not-a-page");
    await expect(
      page.getByRole("heading", { name: "This page doesn't exist" }),
    ).toBeVisible();
    await expect(
      page.getByRole("link", { name: "Back to Apparule" }),
    ).toBeVisible();
    await expect(page.getByText("This page could not be found")).toHaveCount(0);
  });

  test("comparison-table CTAs keep to one line at 390 (no pill wrap)", async ({
    page,
  }) => {
    await page.setViewportSize({ width: 390, height: 844 });
    await page.goto("/");
    const cta = page.getByRole("button", { name: "Start on Cloud" });
    await cta.scrollIntoViewIfNeeded();
    for (const name of ["Start on Cloud", "Self-host it"]) {
      const box = await page.getByRole("button", { name }).boundingBox();
      expect(box, `${name} rendered`).not.toBeNull();
      // sm buttons are h-9 (36px) — a wrapped label pushes past the pill
      expect(box!.height, `${name} single-line height`).toBeLessThanOrEqual(38);
    }
  });
});

// Marketing nav/footer link-parity canon (ratified 2026-07-19):
// the exact link sets and verified URLs, asserted on the live DOM.
test.describe("nav/footer parity canon", () => {
  test("nav carries the four canon links + the Sign in CTA", async ({
    page,
  }) => {
    await page.goto("/");
    const nav = page.getByRole("navigation", { name: "Home" });
    await expect(nav.getByRole("link", { name: "Features" })).toHaveAttribute(
      "href",
      "#product",
    );
    await expect(
      nav.getByRole("link", { name: "For designers" }),
    ).toHaveAttribute("href", "#designers");
    await expect(nav.getByRole("link", { name: "Docs" })).toHaveAttribute(
      "href",
      "https://cuesoft.gitbook.io/apparule",
    );
    // GitHub = compact star badge (canon revision)
    const badge = nav.getByRole("link", {
      name: "Star cuesoftinc/apparule on GitHub",
    });
    await expect(badge).toHaveAttribute(
      "href",
      "https://github.com/cuesoftinc/apparule",
    );
    await expect(badge).toContainText("Star");
    await expect(nav.getByRole("link", { name: "Sign in" })).toHaveAttribute(
      "href",
      "/signin",
    );
    // Try Cloud is the one primary CTA and hands off to /signin
    await nav.getByRole("button", { name: "Try Cloud" }).click();
    await page.waitForURL("**/signin");
  });

  test("footer carries the canon columns, URLs and legal bar", async ({
    page,
  }) => {
    await page.goto("/");
    const footer = page.locator("footer");
    const canon: [string, string][] = [
      ["Docs", "https://cuesoft.gitbook.io/apparule"],
      ["Quickstart", "https://cuesoft.gitbook.io/apparule/setup"],
      // In-product Scalar reference (F0-8) — /docs/api renders the spec.
      ["API reference", "/docs/api"],
      [
        "Self-host guide",
        "https://cuesoft.gitbook.io/apparule/system/deployment",
      ],
      ["GitHub", "https://github.com/cuesoftinc/apparule"],
      ["Discord", "https://discord.gg/CDfZxxrxbb"],
      ["Roadmap", "https://cuesoft.gitbook.io/apparule/product/roadmap"],
      ["CueLABS™", "https://cuelabs.cuesoft.io"],
      ["Privacy", "https://privacy.cuesoft.io"],
      ["Terms", "https://terms.cuesoft.io"],
      ["Status", "https://status.cuesoft.io"],
      ["Cuesoft Inc.", "https://cuesoft.io"],
      [
        "MIT License",
        "https://github.com/cuesoftinc/apparule/blob/main/LICENSE",
      ],
    ];
    for (const [name, href] of canon) {
      await expect(
        footer.getByRole("link", { name, exact: true }),
        `footer link ${name}`,
      ).toHaveAttribute("href", href);
    }
    await expect(
      footer.getByRole("link", { name: /Security policy/ }),
    ).toHaveAttribute(
      "href",
      "https://github.com/cuesoftinc/apparule/blob/main/SECURITY.md",
    );
    await expect(
      footer.getByText(/© Cuesoft Inc\. 2026\. Apparule\. CueLABS™ Division\./),
    ).toBeVisible();
    await expect(
      footer.getByRole("link", { name: "CueLABS™ Division" }),
    ).toHaveAttribute("href", "https://cuelabs.cuesoft.io");
    await expect(footer.getByLabel("Language")).toBeVisible();
    await expect(footer.getByText("Contributing")).toHaveCount(0);
    await expect(footer.getByText("Good first issues")).toHaveCount(0);
  });

  test("below md the canon links live in a hamburger disclosure (390)", async ({
    page,
  }) => {
    await page.setViewportSize({ width: 390, height: 844 });
    await page.goto("/");
    const nav = page.getByRole("navigation", { name: "Home" });

    // the four text links are collapsed…
    await expect(nav.getByRole("link", { name: "Features" })).toBeHidden();
    const trigger = page.getByTestId("nav-menu-button");
    await expect(trigger).toBeVisible();
    await expect(trigger).toHaveAttribute("aria-expanded", "false");

    // …and the disclosure panel carries all four canonical hrefs
    await trigger.click();
    await expect(trigger).toHaveAttribute("aria-expanded", "true");
    const panel = page.getByTestId("nav-menu-panel");
    await expect(panel).toBeVisible();
    const canon: [string, string][] = [
      ["Features", "#product"],
      ["For designers", "#designers"],
      ["Docs", "https://cuesoft.gitbook.io/apparule"],
      ["Sign in", "/signin"],
    ];
    for (const [name, href] of canon) {
      await expect(
        panel.getByRole("link", { name, exact: true }),
        `menu link ${name}`,
      ).toHaveAttribute("href", href);
    }

    // GitHub renders as the same compact star badge as desktop (Codex P2:
    // the panel used to fall back to a plain "GitHub" text link and never
    // read the live count) — neutral "Star" in TEST_MODE (no third-party
    // fetch in CI, accuracy standard).
    const panelBadge = panel.getByRole("link", {
      name: "Star cuesoftinc/apparule on GitHub",
    });
    await expect(panelBadge).toHaveAttribute(
      "href",
      "https://github.com/cuesoftinc/apparule",
    );
    await expect(panelBadge).toContainText("Star");

    // [Revised 2026-07-19 canon] Try Cloud stays visible on the BAR
    // beside the hamburger; the panel carries no duplicate row.
    await expect(nav.getByRole("button", { name: "Try Cloud" })).toBeVisible();
    await expect(panel.getByRole("button", { name: "Try Cloud" })).toHaveCount(
      0,
    );

    // the theme toggle works from inside the panel (fresh boot is light,
    // the design default; light → dark → system)
    await panel.getByRole("button", { name: /^Theme: light/ }).click();
    await expect(page.locator("html")).toHaveAttribute("data-theme", "dark");
    await panel.getByRole("button", { name: /^Theme: dark/ }).click();
    // "system" is stored explicitly; resolved from the OS (light here).
    await expect(page.locator("html")).toHaveAttribute("data-theme", "light");

    // a link click closes the disclosure
    await panel.getByRole("link", { name: "Features" }).click();
    await expect(page.getByTestId("nav-menu-panel")).toBeHidden();
    await expect(trigger).toHaveAttribute("aria-expanded", "false");
  });

  test("below md the footer stacks per the canon: full-width brand, 2-col grid, grouped legal cluster (390)", async ({
    page,
  }) => {
    // Footer mobile structure canon (pinned 2026-07-19): brand
    // block full-width first · 4 link columns in a 2-col grid · divider ·
    // legal bar with © first + one grouped wrapping utilities cluster.
    await page.setViewportSize({ width: 390, height: 844 });
    await page.goto("/");
    const footer = page.locator("footer");
    await footer.scrollIntoViewIfNeeded();
    const heading = (name: string) =>
      footer.getByRole("heading", { name, exact: true });
    const boxOf = async (locator: ReturnType<typeof heading>) => {
      const box = await locator.boundingBox();
      expect(box).not.toBeNull();
      return box!;
    };
    // 2-col grid: Product+Docs share a row, Community+Legal the next
    const product = await boxOf(heading("Product"));
    const docs = await boxOf(heading("Docs"));
    const community = await boxOf(heading("Community"));
    const legal = await boxOf(heading("Legal"));
    expect(Math.abs(product.y - docs.y)).toBeLessThanOrEqual(1);
    expect(Math.abs(community.y - legal.y)).toBeLessThanOrEqual(1);
    expect(product.y).toBeLessThan(community.y);
    // brand block sits first and spans the full container (col-span-2)
    const brand = await boxOf(
      footer.getByText(/AI body measurement and made-to-measure fashion/),
    );
    expect(brand.y).toBeLessThan(product.y);
    expect(brand.width).toBeGreaterThan(300);
    // legal bar: © line first; Security policy + language selector sit in
    // one grouped wrapping cluster after it
    const copyright = await boxOf(footer.getByText(/©/).first());
    const utilities = await boxOf(page.getByTestId("legal-bar-utilities"));
    expect(copyright.y).toBeLessThan(utilities.y + utilities.height);
    const security = await boxOf(
      footer.getByRole("link", { name: "Security policy" }),
    );
    const language = await boxOf(footer.getByLabel("Language"));
    expect(
      Math.abs(
        security.y + security.height / 2 - (language.y + language.height / 2),
      ),
    ).toBeLessThanOrEqual(4);
  });

  test("theme toggle flips and persists on home and dashboard", async ({
    page,
  }) => {
    // marketing surface: fresh boot is light (the design default, key
    // absent) → dark, persisted across reload
    await page.goto("/");
    await page.getByRole("button", { name: /^Theme: light/ }).click();
    await expect(page.locator("html")).toHaveAttribute("data-theme", "dark");
    await page.reload();
    await expect(page.locator("html")).toHaveAttribute("data-theme", "dark");

    // dashboard surface (same apparule.theme key via NavRail toggle):
    // dark → system now stores "system" explicitly; resolved follows the
    // OS again.
    await page.goto("/signin");
    await page.getByRole("button", { name: /continue with google/i }).click();
    await page.waitForURL("**/dashboard");
    await expect(page.locator("html")).toHaveAttribute("data-theme", "dark");
    await page.getByRole("button", { name: /^Theme: dark/ }).click();
    await expect(page.locator("html")).toHaveAttribute("data-theme", "light");
    const stored = await page.evaluate(() =>
      window.localStorage.getItem("apparule.theme"),
    );
    expect(stored).toBe("system");
    await page.reload();
    await expect(page.locator("html")).toHaveAttribute("data-theme", "light");
  });
});

// Cursor affordance [Specified 2026-07-19]: enabled interactive controls
// show the pointer (Tailwind v4 defaults buttons to cursor:default).
test.describe("cursor affordance", () => {
  test("buttons and nav links show cursor: pointer", async ({ page }) => {
    await page.goto("/");
    const buttonCursor = await page
      .getByRole("button", { name: "Try Cloud" })
      .first()
      .evaluate((el) => getComputedStyle(el).cursor);
    expect(buttonCursor).toBe("pointer");
    const linkCursor = await page
      .getByRole("navigation", { name: "Home" })
      .getByRole("link", { name: "Features" })
      .evaluate((el) => getComputedStyle(el).cursor);
    expect(linkCursor).toBe("pointer");
  });
});

// Type contract — the landing's key roles render the Figma Home frame's
// (186:2) computed type: Inter (next/font, variable — real 400/600/700, no
// synthetic bolding) at the ramp's size/line-height, with the type styles'
// tracking pinned by the utilities (Title/24 −0.25px · Display/32 −0.5px).
// Regression lock for the font-weight audit (2026-07-20).
test.describe("type contract — Figma Home frame roles", () => {
  test("per-role computed font-family/weight/size/tracking match the ramp", async ({
    page,
  }) => {
    await page.goto("/");

    const rail = page.getByTestId("walkthrough-rail");
    const roles = [
      {
        role: "hero H1 (Display/32 Bold)",
        locator: page.getByRole("heading", {
          name: "Two photos. A perfect fit.",
        }),
        weight: "700",
        size: "32px",
        lineHeight: "40px",
        letterSpacing: "-0.5px",
      },
      {
        role: "stat-band heading (Title/24 Bold)",
        locator: page.getByRole("heading", {
          name: "Made-to-measure, without the guesswork",
        }),
        weight: "700",
        size: "24px",
        lineHeight: "30px",
        letterSpacing: "-0.25px",
      },
      {
        role: "walkthrough heading (Title/24 Bold)",
        locator: page.getByRole("heading", { name: "How it works" }),
        weight: "700",
        size: "24px",
        lineHeight: "30px",
        letterSpacing: "-0.25px",
      },
      {
        role: "stat value (Display/32 Bold)",
        locator: page.getByText("±0.8 in", { exact: true }),
        weight: "700",
        size: "32px",
        lineHeight: "40px",
        letterSpacing: "-0.5px",
      },
      {
        role: "stat caption (Body/14 Regular)",
        locator: page.getByText(
          "target accuracy vs a professional tape measure",
        ),
        weight: "400",
        size: "14px",
        lineHeight: "20px",
        letterSpacing: "normal",
      },
      {
        role: "step title (Body/16 Semi Bold)",
        locator: rail.getByText("Capture", { exact: true }),
        weight: "600",
        size: "16px",
        lineHeight: "22px",
        letterSpacing: "normal",
      },
      {
        role: "step caption (Body/14 Regular)",
        locator: rail.getByText(
          "Two photos — your measurements, automatically",
        ),
        weight: "400",
        size: "14px",
        lineHeight: "20px",
        letterSpacing: "normal",
      },
    ] as const;

    for (const r of roles) {
      const cs = await r.locator.evaluate((el) => {
        const s = getComputedStyle(el);
        return {
          fontFamily: s.fontFamily,
          fontWeight: s.fontWeight,
          fontSize: s.fontSize,
          lineHeight: s.lineHeight,
          letterSpacing: s.letterSpacing,
        };
      });
      expect.soft(cs.fontFamily, `${r.role} family`).toMatch(/^Inter\b/);
      expect.soft(cs.fontWeight, `${r.role} weight`).toBe(r.weight);
      expect.soft(cs.fontSize, `${r.role} size`).toBe(r.size);
      expect.soft(cs.lineHeight, `${r.role} line-height`).toBe(r.lineHeight);
      expect
        .soft(cs.letterSpacing, `${r.role} letter-spacing`)
        .toBe(r.letterSpacing);
    }

    // The ramp's three weights are real Inter faces (variable font loaded)
    // — a missing weight would silently fall back to synthetic bolding.
    const weightsReal = await page.evaluate(async () => {
      await document.fonts.ready;
      return ["400 14px Inter", "600 16px Inter", "700 24px Inter"].map((f) =>
        document.fonts.check(f),
      );
    });
    expect(weightsReal).toEqual([true, true, true]);
  });

  // Perf canon (audit 2026-07-21, mobile LCP blocker): the hero mock's first
  // feed photo is the LCP element — it alone is priority-loaded, and every
  // demo-pool image serves a right-sized WebP variant through the custom
  // loader (the deploy target has no runtime image optimizer).
  test("LCP image is priority-loaded; demo imagery serves sized WebP", async ({
    page,
  }) => {
    await page.goto("/");

    // The audited LCP element: eager + fetchpriority=high, never lazy.
    const lcp = page.locator(
      'img[alt="Model in an ankara two-piece on the runway"]',
    );
    await expect(lcp).toHaveAttribute("fetchpriority", "high");
    await expect(lcp).not.toHaveAttribute("loading", "lazy");

    // Priority stays exclusive to the LCP candidate (A2 rule): exactly one
    // priority-hinted image on the page.
    expect(await page.locator('img[fetchpriority="high"]').count()).toBe(1);

    // No raw oversized demo JPEGs: every /demo/ img resolves to a variant
    // bucket WebP and carries a srcset (raw <img> regressions have neither).
    const demoImgs = page.locator('img[src*="/demo/"]');
    const count = await demoImgs.count();
    expect(count).toBeGreaterThan(0);
    for (let i = 0; i < count; i++) {
      const img = demoImgs.nth(i);
      const src = await img.getAttribute("src");
      expect
        .soft(src, `img[${i}] src is a sized WebP variant`)
        .toMatch(/\/demo\/[\w-]+\.w(128|384|640|960)\.webp$/);
      expect
        .soft(await img.getAttribute("srcset"), `img[${i}] has a srcset`)
        .toBeTruthy();
    }
  });
});
