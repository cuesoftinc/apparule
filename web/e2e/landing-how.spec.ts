// How It Works (spec C85 P4), in the edition the server was built for: five
// step blocks and five screens, one per step (STEPS.length = the number of
// clips = 5; no step ever shows another step's screen); no step text ever
// dimmed; from 744 one sticky iPhone at its band size that, with each step
// active in turn (its centre on the centre of the viewport below the nav),
// sits fully inside the viewport below the nav, shows that step's own screen
// alone and loaded, plays only that screen, offers its control when the
// screen is a recording, and turns only that step's rule to the accent; a
// step change fades the incoming screen in over the outgoing one, which stays
// opaque, so the screen never washes to the black behind it; under 744 five
// devices, one per step, all equal and centred; and every step's eyebrow and
// title start on the column edge. It prints what it read and fails when it
// reads nothing.
import { expect, test, type Page } from "@playwright/test";
import {
  EDITION,
  VIEWS,
  band,
  deviceMin,
  newView,
  openLanding,
} from "./landing-guard-kit";
import { noWebGL } from "./slideshow-helpers";

interface StepRead {
  /** Each step's own clip (HowItWorks.tsx STEP_CLIPS). */
  clips: string[];
  active: string[];
  accent: string[];
  dimmed: string[];
  layers: {
    clip: string;
    stage: string;
    opacity: number;
    playing: boolean;
    /** A picture, poster or video frame of the page's theme is drawn. */
    drawn: boolean;
  }[];
  device: { top: number; bottom: number; width: number } | null;
  nav: number;
  view: number;
  control: string | null;
}

/**
 * Whether the bezel is the topmost thing at the camera (the island, or the
 * punch hole) of every How It Works device in view: nothing on a screen is
 * ever drawn over the frame. Returns the devices read and those failing.
 */
function bezelOnTop(): { read: number; under: string[] } {
  const under: string[] = [];
  let read = 0;
  for (const device of document.querySelectorAll<HTMLElement>(
    "#how-it-works [data-device]",
  )) {
    const frame = device.querySelector<HTMLElement>("[data-device-frame]");
    const bezel = device.querySelector<SVGElement>("[data-bezel]");
    if (!frame || !bezel || !frame.getClientRects().length) continue;
    const b = frame.getBoundingClientRect();
    const x = b.left + b.width * (205.5 / 411);
    const y =
      b.top +
      b.height * ((bezel.dataset.bezel === "android" ? 26 : 36.5) / 869);
    if (y < 0 || y > window.innerHeight || x < 0 || x > window.innerWidth)
      continue;
    read += 1;
    const was = bezel.style.pointerEvents;
    bezel.style.pointerEvents = "auto";
    const top = document.elementFromPoint(x, y);
    bezel.style.pointerEvents = was;
    if (!top || !bezel.contains(top))
      under.push(
        `${device.closest<HTMLElement>("[data-step]")?.dataset.step ?? "sticky"}: ${top?.tagName.toLowerCase() ?? "nothing"}${top?.getAttribute("data-layer") ? `[data-layer=${top.getAttribute("data-layer")}]` : ""} over the camera`,
      );
  }
  return { read, under };
}

/** Scrolls step `index` to the centre of the viewport below the nav. */
async function centreStep(page: Page, index: number) {
  await page.evaluate((i) => {
    const li = document.querySelectorAll<HTMLElement>(
      "#how-it-works [data-step]",
    )[i];
    const nav =
      parseFloat(getComputedStyle(li).getPropertyValue("--landing-nav-h")) || 0;
    const r = li.getBoundingClientRect();
    const centre = nav + (window.innerHeight - nav) / 2;
    window.scrollTo({
      top: window.scrollY + r.top + r.height / 2 - centre,
      behavior: "instant",
    });
  }, index);
  // a frame to settle the active step, then the 300 ms fade and the 700 ms reveal
  await page.waitForTimeout(1100);
}

function readStep(): StepRead {
  const how = document.querySelector<HTMLElement>("#how-it-works")!;
  const steps = [...how.querySelectorAll<HTMLElement>("[data-step]")];
  const probe = document.createElement("span");
  how.appendChild(probe);
  probe.style.background = "var(--ln-accent)";
  const accentColour = getComputedStyle(probe).backgroundColor;
  probe.remove();
  const opacity = (el: Element) => {
    let o = 1;
    for (let e: Element | null = el; e && e !== how; e = e.parentElement)
      o *= parseFloat(getComputedStyle(e).opacity);
    return o;
  };
  const dimmed: string[] = [];
  const accent: string[] = [];
  for (const li of steps) {
    // step text that has been reached (its top above the reveal line, 88% of
    // the viewport) is full ink: no step is dimmed
    for (const el of li.querySelectorAll("p, h3")) {
      const r = el.getBoundingClientRect();
      const reached = r.bottom > 0 && r.top < 0.88 * window.innerHeight;
      if (reached && el.getClientRects().length && opacity(el) < 1)
        dimmed.push(
          `step ${li.dataset.step} "${(el.textContent ?? "").slice(0, 24)}" at opacity ${opacity(el).toFixed(2)}`,
        );
    }
    const marker = li.querySelector<HTMLElement>("[data-step-marker]");
    if (
      marker &&
      marker.getClientRects().length &&
      getComputedStyle(marker).backgroundColor === accentColour
    )
      accent.push(li.dataset.step ?? "");
  }
  const device = how
    .querySelector<HTMLElement>("[data-step-screens]")
    ?.closest<HTMLElement>("[data-device]");
  const shown = device && device.getClientRects().length ? device : null;
  const box = shown?.getBoundingClientRect();
  return {
    clips: steps.map((s) => s.dataset.stepClip ?? ""),
    active: steps
      .filter((s) => s.hasAttribute("data-active"))
      .map((s) => s.dataset.step ?? ""),
    accent,
    dimmed,
    layers: [
      ...(shown?.querySelectorAll<HTMLElement>("[data-layer]") ?? []),
    ].map((layer) => {
      const visible = (el: Element) => el.getClientRects().length > 0;
      const videos = [...layer.querySelectorAll("video")];
      return {
        clip: layer.dataset.layerClip ?? "",
        stage:
          layer.querySelector<HTMLElement>("[data-recording-screen]")?.dataset
            .recordingScreen ?? "",
        opacity: parseFloat(getComputedStyle(layer).opacity),
        playing: videos.some((v) => !v.paused && !v.ended),
        drawn:
          [...layer.querySelectorAll("img")].some(
            (img) => visible(img) && img.complete && img.naturalWidth > 0,
          ) ||
          videos.some(
            (v) => visible(v) && v.readyState >= 2 && v.style.opacity !== "0",
          ),
      };
    }),
    device: box ? { top: box.top, bottom: box.bottom, width: box.width } : null,
    nav:
      parseFloat(getComputedStyle(how).getPropertyValue("--landing-nav-h")) ||
      0,
    view: window.innerHeight,
    control:
      shown
        ?.querySelector("[data-device-control]")
        ?.getAttribute("aria-label") ?? null,
  };
}

/**
 * Scrolls step `to` to the centre and reads every frame for 450 ms: how much
 * of the screen the layers cover (1 - the product of 1 - each opacity), and
 * whether any layer was caught mid-fade.
 */
async function sampleFade(
  to: number,
): Promise<{ worst: number; at: string; frames: number; faded: boolean }> {
  const how = document.querySelector<HTMLElement>("#how-it-works")!;
  const screens = how.querySelector<HTMLElement>("[data-step-screens]")!;
  const li = how.querySelectorAll<HTMLElement>("[data-step]")[to];
  const nav =
    parseFloat(getComputedStyle(li).getPropertyValue("--landing-nav-h")) || 0;
  const r = li.getBoundingClientRect();
  window.scrollTo({
    top:
      window.scrollY +
      r.top +
      r.height / 2 -
      (nav + (window.innerHeight - nav) / 2),
    behavior: "instant",
  });
  const start = performance.now();
  let worst = 1;
  let at = "";
  let frames = 0;
  let faded = false;
  await new Promise<void>((done) => {
    const read = () => {
      frames += 1;
      const layers = [
        ...screens.querySelectorAll<HTMLElement>("[data-layer]"),
      ].map((l) => ({
        clip: l.dataset.layerClip ?? "",
        o: parseFloat(getComputedStyle(l).opacity),
      }));
      const cover = 1 - layers.reduce((t, l) => t * (1 - l.o), 1);
      if (layers.some((l) => l.o > 0.01 && l.o < 0.99)) faded = true;
      if (cover < worst) {
        worst = cover;
        at = layers
          .filter((l) => l.o > 0.01)
          .map((l) => `${l.clip} ${l.o.toFixed(2)}`)
          .join(", ");
      }
      if (performance.now() - start < 450) requestAnimationFrame(read);
      else done();
    };
    requestAnimationFrame(read);
  });
  return { worst, at, frames, faded };
}

/** The eyebrow and title of every step start on the column edge (±1). */
function readEdges(margin: number): { read: number; out: string[] } {
  const how = document.querySelector<HTMLElement>("#how-it-works")!;
  const container = how.querySelector<HTMLElement>("[data-container]")!;
  const cs = getComputedStyle(container);
  const edge =
    container.getBoundingClientRect().left + parseFloat(cs.paddingLeft);
  const out: string[] = [];
  let read = 0;
  for (const el of how.querySelectorAll<HTMLElement>(
    "[data-step] [data-text-edge]",
  )) {
    if (!el.getClientRects().length) continue;
    read += 1;
    const range = document.createRange();
    range.selectNodeContents(el);
    const left = range.getBoundingClientRect().left;
    if (Math.abs(left - edge) > 1)
      out.push(
        `"${(el.textContent ?? "").slice(0, 24)}" starts at ${left.toFixed(1)}, not on the column edge ${edge.toFixed(1)}`,
      );
  }
  if (Math.abs(edge - Math.max(margin, (window.innerWidth - 1200) / 2)) > 1)
    out.push(`the column edge is ${edge.toFixed(1)}`);
  return { read, out };
}

for (const width of [834, 744, 1440, 1180] as const)
  test(`P4 ${EDITION} ${VIEWS[width].name}: one sticky device shows the active step alone, inside the viewport, at its band size`, async ({
    browser,
  }) => {
    test.setTimeout(3 * 60_000);
    const view = VIEWS[width];
    const { context, page } = await newView(browser, view, "light");
    await noWebGL(page);
    await openLanding(page);
    const out: string[] = [];
    const steps = await page.locator("#how-it-works [data-step]").count();
    expect(steps, "step blocks").toBe(5);
    const min = deviceMin("single", width, view.height);
    let read = 0;
    let played = 0;
    let bezels = 0;
    for (let i = 0; i < steps; i += 1) {
      await centreStep(page, i);
      const r = await page.evaluate(readStep);
      read += 1;
      const n = i + 1;
      const own = r.clips[i];
      if (i === 0) {
        // five steps, five screens: each step's own, none shared
        if (r.layers.length !== steps)
          out.push(`the device holds ${r.layers.length} screens, not ${steps}`);
        const clips = r.layers.map((l) => l.clip).join();
        if (clips !== r.clips.join())
          out.push(
            `the device holds ${clips}, not the steps' ${r.clips.join()}`,
          );
        if (new Set(r.clips).size !== steps)
          out.push(`the steps' clips repeat: ${r.clips.join()}`);
      }
      if (r.active.join() !== String(n))
        out.push(
          `step ${n} centred, but the active step is ${r.active.join() || "none"}`,
        );
      if (r.accent.join() !== String(n))
        out.push(
          `step ${n} centred, but the accent rule is on ${r.accent.join() || "none"}`,
        );
      out.push(...r.dimmed);
      if (!r.device) {
        out.push(`step ${n}: no sticky device shown`);
        continue;
      }
      if (r.device.width < min - 0.5)
        out.push(
          `step ${n}: the device is ${r.device.width.toFixed(1)} wide, under ${min.toFixed(1)}`,
        );
      if (r.device.top < r.nav - 0.5 || r.device.bottom > r.view + 0.5)
        out.push(
          `step ${n}: the device runs ${r.device.top.toFixed(1)} to ${r.device.bottom.toFixed(1)}, outside the viewport below the nav (${r.nav} to ${r.view})`,
        );
      const shown = r.layers.filter((l) => l.opacity > 0.01);
      if (
        shown.length !== 1 ||
        shown[0].clip !== own ||
        shown[0].opacity < 0.99
      )
        out.push(
          `step ${n}: the screen shows ${shown.map((l) => `${l.clip} at ${l.opacity.toFixed(2)}`).join(", ") || "nothing"}, not its own ${own} alone`,
        );
      const mine = r.layers.find((l) => l.clip === own);
      if (!mine || mine.stage === "pending" || !mine.drawn)
        out.push(
          `step ${n}: its own screen ${own} draws nothing (stage ${mine?.stage || "none"})`,
        );
      for (const l of r.layers)
        if (l.playing && l.clip !== own)
          out.push(`step ${n}: the hidden ${l.clip} recording plays`);
      if (r.layers.some((l) => l.playing)) played += 1;
      const top = await page.evaluate(bezelOnTop);
      bezels += top.read;
      out.push(...top.under.map((u) => `step ${n}: ${u}`));
      if (mine?.stage === "recording" && !r.control)
        out.push(`step ${n}: its recording has no control`);
      if (mine && mine.stage !== "recording" && r.control)
        out.push(`step ${n}: its still offers ${r.control}`);
    }
    // a step change: the incoming screen fades in over the outgoing one,
    // which stays opaque, so at no frame does the black behind them show
    // (cover = 1 - the product of each layer's transparency)
    let fades = 0;
    let frames = 0;
    for (const [from, to] of [
      [0, 1],
      [1, 2],
      [3, 2],
    ] as const) {
      await centreStep(page, from);
      const r = await page.evaluate(sampleFade, to);
      fades += 1;
      frames += r.frames;
      if (r.worst < 0.99)
        out.push(
          `step ${from + 1} to ${to + 1}: the screen is ${(r.worst * 100).toFixed(0)}% covered mid-fade (${r.at})`,
        );
      if (!r.faded)
        out.push(
          `step ${from + 1} to ${to + 1}: no frame of the 300 ms fade was seen`,
        );
    }
    // the first steps of a clip that are reached play it (motion on, no Save-Data)
    const edges = await page.evaluate(readEdges, band(width).margin);
    out.push(...edges.out);
    console.info(
      `P4 ${EDITION} ${view.name}: read ${steps} steps, ${read} active positions, ${played} with the shown screen playing, ${fades} step changes over ${frames} frames, ${bezels} bezels on top, ${edges.read} text edges; ${out.length} findings`,
    );
    expect(read).toBe(5);
    expect(bezels, "bezels read").toBe(5);
    expect(frames, "fade frames read").toBeGreaterThan(fades * 5);
    expect(edges.read, "text edges read").toBe(10);
    expect(played, "positions where the shown recording plays").toBeGreaterThan(
      0,
    );
    expect(out).toEqual([]);
    await context.close();
  });

test(`P4 ${EDITION} iPhone 393: the steps stack, five equal centred devices, one per step, text on the margin`, async ({
  browser,
}) => {
  const view = VIEWS[393];
  const { context, page } = await newView(browser, view, "light", {
    motionOff: true,
  });
  await noWebGL(page);
  await openLanding(page);
  const r = await page.evaluate(() => {
    const how = document.querySelector<HTMLElement>("#how-it-works")!;
    const container = how.querySelector<HTMLElement>("[data-container]")!;
    const cs = getComputedStyle(container);
    const c = container.getBoundingClientRect();
    const mid =
      c.left +
      parseFloat(cs.paddingLeft) +
      (c.width - parseFloat(cs.paddingLeft) - parseFloat(cs.paddingRight)) / 2;
    const devices = [...how.querySelectorAll<HTMLElement>("[data-device]")]
      .filter((d) => d.getClientRects().length)
      .map((d) => {
        // the frames are one size; only a recording holds its control row under it
        const b = d
          .querySelector<HTMLElement>("[data-device-frame]")!
          .getBoundingClientRect();
        const step = d.closest<HTMLElement>("[data-step]");
        const screen = d.querySelector<HTMLElement>("[data-recording-screen]");
        return {
          width: b.width,
          height: b.height,
          centre: b.left + b.width / 2,
          step: step?.dataset.step ?? "",
          clip: step?.dataset.stepClip ?? "",
          stage: screen?.dataset.recordingScreen ?? "",
        };
      });
    return {
      steps: how.querySelectorAll("[data-step]").length,
      markers: [...how.querySelectorAll("[data-step-marker]")].filter(
        (m) => m.getClientRects().length,
      ).length,
      layers: how.querySelectorAll("[data-layer]").length,
      sticky: !!how.querySelector("[data-step-screens]")?.getClientRects()
        .length,
      mid,
      devices,
    };
  });
  const edges = await page.evaluate(readEdges, 16);
  const out = [...edges.out];
  let bezels = 0;
  for (let i = 0; i < 5; i += 1) {
    await page.evaluate((k) => {
      document
        .querySelectorAll<HTMLElement>("#how-it-works [data-step-device]")
        [k]?.scrollIntoView({ block: "center", behavior: "instant" });
    }, i);
    await page.waitForTimeout(150);
    const top = await page.evaluate(bezelOnTop);
    bezels += top.read;
    out.push(...top.under);
  }
  const widths = r.devices.map((d) => d.width);
  const heights = r.devices.map((d) => d.height);
  // five steps, five devices: one in each step, each on its own screen
  if (r.devices.length !== r.steps)
    out.push(`${r.devices.length} devices, not one per step (${r.steps})`);
  if (r.layers !== r.steps)
    out.push(`the step screens are ${r.layers}, not one per step (${r.steps})`);
  const placed = r.devices.map((d) => d.step).join();
  if (placed !== "1,2,3,4,5")
    out.push(`the devices sit in steps ${placed}, not 1 to 5`);
  if (new Set(r.devices.map((d) => d.clip)).size !== r.devices.length)
    out.push(
      `the devices repeat a screen: ${r.devices.map((d) => d.clip).join()}`,
    );
  for (const d of r.devices)
    if (d.stage === "pending" || !d.stage)
      out.push(`step ${d.step}: its device has no screen (${d.stage})`);
  if (widths.length && Math.max(...widths) - Math.min(...widths) > 0.5)
    out.push(`devices differ in width (${widths.join(", ")})`);
  if (heights.length && Math.max(...heights) - Math.min(...heights) > 0.5)
    out.push(`devices differ in height (${heights.join(", ")})`);
  for (const d of r.devices) {
    if (d.width < 259.5) out.push(`a device is ${d.width} wide, under 260`);
    if (Math.abs(d.centre - r.mid) > 0.5)
      out.push(
        `a device is centred at ${d.centre.toFixed(1)}, not ${r.mid.toFixed(1)}`,
      );
  }
  if (r.markers) out.push(`${r.markers} step rules show on a phone`);
  if (r.sticky) out.push("the sticky device shows on a phone");
  console.info(
    `P4 ${EDITION} iPhone 393: read ${r.steps} steps, ${r.devices.length} devices, ${bezels} bezels on top, ${edges.read} text edges; ${out.length} findings`,
  );
  expect(bezels, "bezels read").toBeGreaterThanOrEqual(5);
  expect(r.steps).toBe(5);
  expect(r.devices.length, "devices read").toBe(5);
  expect(edges.read, "text edges read").toBe(10);
  expect(out).toEqual([]);
  await context.close();
});

// Entering the section (P4 check, "from 744 up, the device sits fully inside
// the viewport below the nav whenever a step is active"): walking down from a
// screen above How It Works to step 1, at every stop where a step is active
// (its rule accent, a screen playing), the whole sticky device, control row
// included, is inside the viewport under the nav. Once inside, step 1 plays.
for (const width of [1440, 1180, 834, 744] as const)
  test(`P4 ${EDITION} ${VIEWS[width].name}: nothing plays or marks a step while the device is partly off screen`, async ({
    browser,
  }) => {
    test.setTimeout(2 * 60_000);
    const view = VIEWS[width];
    const { context, page } = await newView(browser, view, "light");
    await noWebGL(page);
    await openLanding(page);
    // from a screen above the section, an eighth of a screen at a time, to
    // where step 1 is centred (read at each stop: the page above may settle)
    const step1 = () =>
      page.evaluate(() => {
        const how = document.querySelector<HTMLElement>("#how-it-works")!;
        const first = how.querySelector<HTMLElement>("[data-step]")!;
        const nav =
          parseFloat(
            getComputedStyle(how).getPropertyValue("--landing-nav-h"),
          ) || 0;
        const r = first.getBoundingClientRect();
        return r.top + r.height / 2 - (nav + (innerHeight - nav) / 2);
      });
    await page.evaluate(() => {
      const how = document.querySelector<HTMLElement>("#how-it-works")!;
      window.scrollTo({
        top: Math.max(
          0,
          scrollY + how.getBoundingClientRect().top - innerHeight,
        ),
        behavior: "instant",
      });
    });
    const out: string[] = [];
    let stops = 0;
    let active = 0;
    let playedInside = false;
    for (let left = await step1(); stops < 80; left = await step1()) {
      const by = Math.min(Math.round(view.height / 8), Math.max(0, left));
      await page.evaluate(
        (v) => window.scrollBy({ top: v, behavior: "instant" }),
        by,
      );
      await page.waitForTimeout(450);
      const r = await page.evaluate(() => {
        const how = document.querySelector<HTMLElement>("#how-it-works")!;
        const nav =
          parseFloat(
            getComputedStyle(how).getPropertyValue("--landing-nav-h"),
          ) || 0;
        const device = [
          ...how.querySelectorAll<HTMLElement>("[data-device]"),
        ].find(
          (d) =>
            d.getClientRects().length && d.querySelector("[data-step-screens]"),
        );
        const b = device?.getBoundingClientRect();
        const playing = [
          ...how.querySelectorAll<HTMLVideoElement>(
            "[data-step-screens] video",
          ),
        ].some((v) => !v.paused && !v.ended);
        const marked = how.querySelector("[data-step][data-active]") !== null;
        return {
          y: scrollY,
          playing,
          marked,
          inside: !!b && b.top >= nav - 0.5 && b.bottom <= innerHeight + 0.5,
          box: b ? `${b.top.toFixed(1)} to ${b.bottom.toFixed(1)}` : "none",
          nav,
          view: innerHeight,
        };
      });
      stops += 1;
      if (r.playing || r.marked) {
        active += 1;
        if (!r.inside)
          out.push(
            `at ${Math.round(r.y)}: a step is ${r.playing ? "playing" : "marked"} while the device runs ${r.box}, outside ${r.nav} to ${r.view}`,
          );
        else if (r.playing) playedInside = true;
      }
      if (by === 0) break;
    }
    // step 1 centred: the device is in and its recording plays
    await page.waitForTimeout(1200);
    if (!playedInside) {
      const playing = await page.evaluate(() =>
        [
          ...document.querySelectorAll<HTMLVideoElement>(
            "#how-it-works [data-step-screens] video",
          ),
        ].some((v) => !v.paused && !v.ended),
      );
      if (!playing) out.push("step 1 centred, but its recording never plays");
    }
    console.info(
      `P4 ${EDITION} ${view.name} entering: read ${stops} stops, ${active} with a step active; ${out.length} findings`,
    );
    expect(stops, "stops read").toBeGreaterThan(5);
    expect(active, "stops with a step active").toBeGreaterThan(0);
    expect(out).toEqual([]);
    await context.close();
  });
