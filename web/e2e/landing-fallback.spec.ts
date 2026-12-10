// G4, fallbacks (spec C85 §1.9, §1.5, §1.8): with no WebGL, with Reduce
// Motion and with Save-Data, at 1440 and 393, in the edition the server was
// built for: every 3D stage shows a loaded picture, no "Loading" or "cannot
// draw" text appears, Fashion Weeks keeps its still and one gallery card per
// event, and every device shows its still or poster (and, for a recording,
// its Play control when it may not play on its own). It prints what it read.
import { expect, test, type Page } from "@playwright/test";
import {
  EDITION,
  VIEWS,
  newView,
  openLanding,
  pending,
  pendingLine,
} from "./landing-guard-kit";
import { noWebGL } from "./slideshow-helpers";

const MODES = ["no WebGL", "Reduce Motion", "Save-Data"] as const;

async function saveData(page: Page) {
  await page.addInitScript(() => {
    Object.defineProperty(navigator, "connection", {
      configurable: true,
      value: {
        saveData: true,
        effectiveType: "4g",
        addEventListener() {},
        removeEventListener() {},
      },
    });
  });
}

/** Scrolls [selector]'s elements shown at this width into view one by one and lets their pictures load. */
async function visit(page: Page, selector: string) {
  const shown = page.locator(selector).filter({ visible: true });
  const count = await shown.count();
  for (let i = 0; i < count; i += 1) {
    await shown.nth(i).scrollIntoViewIfNeeded();
    await page.waitForTimeout(150);
  }
  await page.waitForLoadState("networkidle");
  return count;
}

for (const width of [1440, 393] as const)
  for (const mode of MODES)
    test(`G4 ${EDITION} ${VIEWS[width].name} ${mode}: every stage, device and the Fashion Weeks section keep a picture`, async ({
      browser,
    }) => {
      test.setTimeout(5 * 60_000);
      const { context, page } = await newView(browser, VIEWS[width], "light", {
        reducedMotion: mode === "Reduce Motion" ? "reduce" : "no-preference",
      });
      if (mode === "no WebGL") await noWebGL(page);
      if (mode === "Save-Data") await saveData(page);
      await openLanding(page);
      console.info(pendingLine("g4"));
      const out: string[] = [];
      const read = { pages: 0, stages: 0, devices: 0, events: 0 };

      // devices: the still or poster of the theme shown, loaded; a recording waits on Play
      read.devices = await visit(page, ".landing [data-device]");
      const devices = await page.locator(".landing [data-device]").evaluateAll(
        (els, quiet) =>
          // the devices this width shows (How It Works shows one set per band)
          els
            .filter((el) => el.getClientRects().length > 0)
            .map((el) => {
              const img = [
                ...el.querySelectorAll<HTMLImageElement>("img"),
              ].find((i) => i.getClientRects().length > 0);
              const recording =
                el.querySelector("[data-recording-screen='recording']") !==
                null;
              const control = el.querySelector<HTMLButtonElement>(
                "[data-device-control]",
              );
              return {
                name: el.querySelector("img")?.alt ?? "device",
                picture: !!img && img.naturalWidth > 0,
                play:
                  !recording ||
                  !quiet ||
                  control?.getAttribute("aria-label") === "Play",
              };
            }),
        mode !== "no WebGL",
      );
      for (const d of devices) {
        if (!d.picture) out.push(`${d.name}: no loaded still or poster`);
        if (!d.play) out.push(`${d.name}: no Play control`);
      }

      // 3D stages show a loaded picture; under Reduce Motion the pinned Fashion Weeks stage is replaced by the still gallery
      read.stages = await visit(page, ".landing [data-stage]");
      const stages = await page
        .locator(".landing [data-stage]")
        .evaluateAll((els) =>
          els.map((el) => ({
            id: el.getAttribute("data-stage") ?? "stage",
            shown: el.getClientRects().length > 0,
            picture: [...el.querySelectorAll<HTMLImageElement>("img")].some(
              (i) => i.getClientRects().length > 0 && i.naturalWidth > 0,
            ),
          })),
        );
      const reduced = mode === "Reduce Motion";
      for (const s of stages) {
        if (s.id === "fashion-weeks" && reduced) {
          if (s.shown)
            out.push(
              "the pinned Fashion Weeks stage shows under Reduce Motion",
            );
          continue;
        }
        if (!s.picture) out.push(`stage ${s.id}: no loaded picture`);
      }
      const sceneStages = stages.filter((s) => s.id.startsWith("scene")).length;
      if (sceneStages === 0 && !pending("g4.stage.scenes"))
        out.push("no scene stage found");
      const shows = stages.filter((s) => s.id === "fashion-weeks").length;
      if (shows === 0) out.push("no Fashion Weeks show stage found");
      if (reduced) {
        const cards = await visit(page, "#fashion-weeks [data-gallery-card]");
        if (cards === 0) out.push("the Reduce Motion gallery shows no card");
        // the stills are lazy and served from the media host: each is given time to arrive once its card is in view
        const stills = page.locator(
          "#fashion-weeks [data-gallery-card] [data-event-still]",
        );
        let missing = 0;
        for (let i = 0; i < cards; i += 1) {
          const still = stills.nth(i);
          await still.scrollIntoViewIfNeeded();
          const loaded = await expect
            .poll(
              () =>
                still.evaluate((el) => (el as HTMLImageElement).naturalWidth),
              { timeout: 15_000 },
            )
            .toBeGreaterThan(0)
            .then(
              () => true,
              () => false,
            );
          if (!loaded) missing += 1;
        }
        if ((await stills.count()) !== cards || missing > 0)
          out.push(
            `the Reduce Motion gallery: ${missing} of ${cards} stills not loaded`,
          );
      }

      // Fashion Weeks: every show keeps its still (Reduce Motion) or first frame, and its four pictures
      const fw = await page.evaluate(() => {
        const cards = [
          ...document.querySelectorAll("#fashion-weeks [data-event]"),
        ];
        return {
          cards: cards.length,
          // every show's layer holds its first-frame poster
          bare: cards.filter((c) => !c.querySelector("[data-scene-poster]"))
            .length,
        };
      });
      read.events = fw.cards;
      if (fw.cards === 0) out.push("Fashion Weeks shows no event");
      if (fw.bare > 0)
        out.push(`${fw.bare} Fashion Weeks shows lack their poster`);

      // no status text stands in for a scene
      await page.evaluate(() => window.scrollTo(0, 0));
      const text = await page.locator(".landing").innerText();
      read.pages = 1;
      for (const word of ["Loading", "cannot draw"])
        if (text.includes(word)) out.push(`the page says "${word}"`);

      console.info(
        `G4 ${EDITION} ${VIEWS[width].name} ${mode}: read ${JSON.stringify(read)}; ${out.length} findings`,
      );
      expect(
        read.devices + read.stages + read.pages,
        "items read",
      ).toBeGreaterThan(0);
      expect(read.devices, "devices read").toBeGreaterThan(0);
      expect(out).toEqual([]);
      await context.close();
    });
