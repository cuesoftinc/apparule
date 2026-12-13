// The landing's motion layer: nothing is hidden without script, every reveal
// ends visible with its animated properties released, Reduce Motion moves
// nothing, cards tilt only under a hovering mouse, shake on a tap and slide
// out through the top, and the phones (the app's recordings) float, tilt and
// shake only while seen, and rest on their last frame under Reduce Motion.
import { expect, test, type Page } from "@playwright/test";
import { noWebGL } from "./slideshow-helpers";

// the scroll scenes are not under test here and render in software on a runner
test.beforeEach(async ({ page }) => {
  await noWebGL(page);
});

async function scrollThrough(page: Page) {
  const total = await page.evaluate(
    () => document.documentElement.scrollHeight,
  );
  for (let y = 0; y < total; y += 500) {
    await page.evaluate((to) => window.scrollTo(0, to), y);
    await page.waitForTimeout(60);
  }
  await page.evaluate(() =>
    window.scrollTo(0, document.documentElement.scrollHeight),
  );
  await page.waitForTimeout(2500);
}

const AT_REST = () =>
  [...document.querySelectorAll<HTMLElement>("[data-reveal]")]
    .filter((el) => {
      if (el.dataset.exit === "out" || el.dataset.wiggling) return false;
      const cs = getComputedStyle(el);
      return (
        el.getClientRects().length > 0 &&
        (cs.opacity !== "1" ||
          cs.translate !== "none" ||
          cs.scale !== "none" ||
          cs.rotate !== "none" ||
          cs.filter !== "none" ||
          cs.willChange !== "auto")
      );
    })
    .map((el) => `${el.tagName}.${String(el.className).slice(0, 40)}`);

test("without script every reveal is visible and at rest", async ({
  browser,
  baseURL,
}) => {
  const context = await browser.newContext({ javaScriptEnabled: false });
  const page = await context.newPage();
  await page.goto(`${baseURL}/`, { waitUntil: "load" });
  await page.waitForTimeout(3000);
  expect(await page.locator("[data-reveal]").count()).toBeGreaterThan(40);
  expect(await page.evaluate(AT_REST)).toEqual([]);
  await context.close();
});

test("Reduce Motion: reveals are opacity fades only and nothing tilts or drifts", async ({
  browser,
  baseURL,
}) => {
  const context = await browser.newContext({
    reducedMotion: "reduce",
    viewport: { width: 1280, height: 800 },
  });
  const page = await context.newPage();
  await page.addInitScript(() => {
    const seen = new Set<string>();
    (window as unknown as { __props: Set<string> }).__props = seen;
    const scan = () => {
      for (const a of document.getAnimations())
        for (const k of (a.effect as KeyframeEffect | null)?.getKeyframes() ??
          [])
          for (const p of Object.keys(k))
            if (
              !["offset", "easing", "composite", "computedOffset"].includes(p)
            )
              seen.add(p);
      requestAnimationFrame(scan);
    };
    requestAnimationFrame(scan);
  });
  await page.goto(`${baseURL}/`);
  await expect(page.locator(".landing")).toHaveAttribute(
    "data-motion",
    "reduced",
  );
  await page.mouse.move(900, 400);
  await page.mouse.move(930, 430);
  await scrollThrough(page);
  const props = await page.evaluate(() => [
    ...(window as unknown as { __props: Set<string> }).__props,
  ]);
  expect(props.filter((p) => p !== "opacity")).toEqual([]);
  expect(await page.locator("[data-tilting]").count()).toBe(0);
  expect(
    await page
      .locator("[data-parallax]")
      .evaluateAll((els) =>
        els.map((el) => (el as HTMLElement).style.transform),
      ),
  ).toEqual(
    expect.not.arrayContaining([expect.stringContaining("translate3d")]),
  );
  await context.close();
});

test("a card tilts under a mouse and springs back on leave", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1280, height: 800 });
  await page.goto("/");
  await scrollThrough(page);
  const card = page.locator("#marketplace [data-tilt]").nth(1);
  await card.scrollIntoViewIfNeeded();
  await page.waitForTimeout(800);
  const box = (await card.boundingBox())!;
  await page.mouse.move(box.x + box.width * 0.85, box.y + box.height * 0.2, {
    steps: 5,
  });
  await expect(card).toHaveAttribute("data-tilting", "true");
  await expect
    .poll(() => card.evaluate((el) => getComputedStyle(el).transform))
    .toContain("matrix3d");
  await page.mouse.move(2, 2, { steps: 4 });
  await expect(card).not.toHaveAttribute("data-tilting", "true");
  await expect
    .poll(() => card.evaluate((el) => getComputedStyle(el).transform), {
      timeout: 4000,
    })
    .toBe("none");
});

// no card shakes (owner, 13 Dec 2026): a tap on a card leaves it still
test("a tap never shakes a card (touch, iPad portrait)", async ({
  browser,
  baseURL,
}) => {
  const context = await browser.newContext({
    viewport: { width: 744, height: 1133 },
    hasTouch: true,
    isMobile: true,
  });
  const page = await context.newPage();
  await page.goto(`${baseURL}/`);
  await page
    .locator("#marketplace [data-tilt]")
    .nth(1)
    .scrollIntoViewIfNeeded();
  await page.waitForTimeout(2200);
  const card = page.locator("#marketplace [data-tilt]").nth(1);
  const box = (await card.boundingBox())!;
  await page.touchscreen.tap(box.x + box.width / 2, box.y + box.height / 2);
  expect(
    await card.evaluate((el) =>
      el
        .getAnimations()
        .some(
          (a) =>
            (a.effect as KeyframeEffect).composite === "add" &&
            a.playState === "running",
        ),
    ),
  ).toBe(false);
  await context.close();
});

test("phones float only while on screen, one recording at a time", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1280, height: 800 });
  await page.goto("/");
  await page.evaluate(() =>
    document.querySelector("#designers .ln-live")?.scrollIntoView({
      block: "center",
    }),
  );
  // the two phones of For Designers are in the window: each is on
  await expect
    .poll(() => page.locator("#designers .ln-live[data-live='on']").count())
    .toBe(2);
  expect(
    await page.locator("#get-the-app .ln-live[data-live='off']").count(),
  ).toBeGreaterThan(0);
  const floating = (selector: string) =>
    page
      .locator(selector)
      .first()
      .evaluate((el) =>
        el
          .getAnimations()
          .filter((a) => (a as CSSAnimation).animationName === "lp-float")
          .map((a) => a.playState),
      );
  // A jump this large reads as a flick, which holds the phones still until the scroll settles.
  await expect
    .poll(() => floating("#designers .ln-live[data-live='on']"))
    .toEqual(["running"]);
  // recordings play one section at a time: the devices of one group play together
  expect(
    await page.evaluate(
      () =>
        new Set(
          [...document.querySelectorAll("video")]
            .filter((v) => !v.paused && !v.ended)
            .map((v) => v.closest("section")?.id),
        ).size,
    ),
  ).toBeLessThanOrEqual(1);
  await page.evaluate(() => window.scrollTo(0, 0));
  await expect
    .poll(() => page.locator("#designers .ln-live[data-live='off']").count())
    .toBe(2);
  await expect
    .poll(() => floating("#designers .ln-live[data-live='off']"))
    .toEqual(["paused"]);
});

test("Reduce Motion: phones rest on their last frame, offer Play and never float", async ({
  browser,
  baseURL,
}) => {
  const context = await browser.newContext({ reducedMotion: "reduce" });
  const page = await context.newPage();
  await page.goto(`${baseURL}/`);
  await scrollThrough(page);
  const phones = await page.locator(".ln-live").count();
  expect(phones, "phones read").toBeGreaterThan(8);
  expect(await page.locator(".ln-live[data-live]").count()).toBe(0);
  expect(
    await page
      .locator(".ln-live")
      .evaluateAll(
        (els) =>
          els.filter((el) =>
            el
              .getAnimations()
              .some((a) => (a as CSSAnimation).animationName === "lp-float"),
          ).length,
      ),
    "phones floating",
  ).toBe(0);
  // no recording starts: every video rests where it began
  expect(
    await page.evaluate(
      () =>
        [...document.querySelectorAll("video[data-clip-video]")].filter(
          (v) => !(v as HTMLVideoElement).paused,
        ).length,
    ),
  ).toBe(0);
  // a recorded phone shows its last frame, never its first, and offers Play
  const posters = await page
    .locator(".ln-live [data-poster]")
    .evaluateAll((els) => ({
      first: els.filter(
        (el) =>
          (el as HTMLElement).dataset.poster === "first" &&
          getComputedStyle(el).display !== "none",
      ).length,
      last: els.filter(
        (el) =>
          (el as HTMLElement).dataset.poster === "last" &&
          getComputedStyle(el).display !== "none",
      ).length,
    }));
  expect(posters.first, "first frames shown").toBe(0);
  expect(posters.last, "last frames shown").toBeGreaterThan(0);
  expect(
    await page
      .locator(".ln-live [data-device-control]")
      .evaluateAll((els) => [
        ...new Set(els.map((el) => el.getAttribute("aria-label"))),
      ]),
  ).toEqual(["Play"]);
  await context.close();
});

// iOS Safari shakes a pinned (sticky) stage while the page scrolls when any ancestor between it and the page is a
// stacking context (isolation, a z-index, a transform, a filter, opacity, will-change or contain); a stacking
// context on the stage itself is harmless (owner, 13 Dec 2026: the steps and the 3D scenes shook on an iPhone).
for (const width of [390, 1440]) {
  test(`no pinned stage sits inside a stacking context (${width})`, async ({
    page,
  }) => {
    await page.setViewportSize({ width, height: 860 });
    await page.goto("/");
    const offenders = await page.evaluate(() => {
      const found: string[] = [];
      const stages = [...document.querySelectorAll<HTMLElement>("*")].filter(
        (el) => getComputedStyle(el).position === "sticky",
      );
      for (const stage of stages) {
        for (
          let node = stage.parentElement;
          node && node !== document.documentElement;
          node = node.parentElement
        ) {
          const cs = getComputedStyle(node);
          const parent = node.parentElement
            ? getComputedStyle(node.parentElement).display
            : "";
          const why = [
            cs.isolation === "isolate" && "isolation",
            cs.zIndex !== "auto" &&
              (cs.position !== "static" || /flex|grid/.test(parent)) &&
              `z-index ${cs.zIndex}`,
            cs.transform !== "none" && "transform",
            cs.filter !== "none" && "filter",
            parseFloat(cs.opacity) < 1 && "opacity",
            cs.willChange !== "auto" && "will-change",
            cs.contain !== "none" && "contain",
          ].filter(Boolean);
          if (why.length)
            found.push(
              `${node.tagName.toLowerCase()}#${node.id} .${String(node.className).slice(0, 40)}: ${why.join(", ")}`,
            );
        }
      }
      return found;
    });
    expect(offenders).toEqual([]);
  });
}
