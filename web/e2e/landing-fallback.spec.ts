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

      // 3D stages show a loaded picture
      read.stages = await visit(page, ".landing [data-stage]");
      const stages = await page
        .locator(".landing [data-stage]")
        .evaluateAll((els) =>
          els.map((el) => ({
            id: el.getAttribute("data-stage") ?? "stage",
            picture: [...el.querySelectorAll<HTMLImageElement>("img")].some(
              (i) => i.getClientRects().length > 0 && i.naturalWidth > 0,
            ),
          })),
        );
      for (const s of stages)
        if (!s.picture) out.push(`stage ${s.id}: no loaded picture`);
      const sceneStages = stages.filter((s) => s.id.startsWith("scene")).length;
      if (sceneStages === 0 && !pending("g4.stage.scenes"))
        out.push("no scene stage found");
      const fwStage = stages.some((s) => s.id === "fashion-weeks");
      if (!fwStage && !pending("g4.stage.fashion-weeks"))
        out.push("no Fashion Weeks stage found");

      // Fashion Weeks: its still, then one gallery card per event
      const fw = await page.evaluate(() => {
        const section = document.querySelector("#fashion-weeks");
        const cards = [
          ...(section?.querySelectorAll("[data-testid='fashion-slide']") ?? []),
        ].filter(
          (c) =>
            c.getClientRects().length > 0 &&
            c.closest("[data-testid='fashion-gallery']"),
        );
        const total = Number(
          (
            section?.querySelector("[data-testid='fashion-meta']")
              ?.textContent ?? ""
          ).match(/\/\s*(\d+)/)?.[1] ?? 0,
        );
        const still = [
          ...(section?.querySelectorAll<HTMLImageElement>(
            "[data-fw-still] img, img[data-fw-still]",
          ) ?? []),
        ].some((i) => i.getClientRects().length > 0);
        return { cards: cards.length, total, still };
      });
      read.events = fw.cards;
      const galleryDue =
        mode === "Reduce Motion" ||
        !pending("g4.fashion-weeks.gallery-without-motion");
      if (galleryDue && (fw.total === 0 || fw.cards !== fw.total))
        out.push(
          `Fashion Weeks shows ${fw.cards} gallery cards for ${fw.total} events`,
        );
      if (!fw.still && !pending("g4.fashion-weeks.still"))
        out.push("Fashion Weeks has no still");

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
