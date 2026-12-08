// How It Works (spec C85 P4), in the edition the server was built for: five
// step blocks; no step text ever dimmed; from 744 one sticky iPhone at its
// band size that, with each step active in turn (its centre on the centre of
// the viewport below the nav), sits fully inside the viewport below the nav,
// shows that step's screen alone (a 300 ms cross-fade; a step whose clip is
// pending keeps the screen before it), plays only that screen, and turns
// only that step's rule to the accent; under 744 one device per recorded
// step, all equal and centred; and every step's eyebrow and title start on
// the column edge. It prints what it read and fails when it reads nothing.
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
  /** Each step's own clip and the screen it shows (HowItWorks.tsx STEP_CLIPS, screenOf). */
  clips: { own: string; shows: string }[];
  active: string[];
  accent: string[];
  dimmed: string[];
  layers: { clip: string; opacity: number; playing: boolean }[];
  device: { top: number; bottom: number; width: number } | null;
  nav: number;
  view: number;
  control: string | null;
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
    clips: steps.map((s) => ({
      own: s.dataset.stepClip ?? "",
      shows: s.dataset.stepShows ?? "",
    })),
    active: steps
      .filter((s) => s.hasAttribute("data-active"))
      .map((s) => s.dataset.step ?? ""),
    accent,
    dimmed,
    layers: [
      ...(shown?.querySelectorAll<HTMLElement>("[data-layer]") ?? []),
    ].map((layer) => ({
      clip: layer.dataset.layerClip ?? "",
      opacity: parseFloat(getComputedStyle(layer).opacity),
      playing: [...layer.querySelectorAll("video")].some(
        (v) => !v.paused && !v.ended,
      ),
    })),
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
    for (let i = 0; i < steps; i += 1) {
      await centreStep(page, i);
      const r = await page.evaluate(readStep);
      read += 1;
      const n = i + 1;
      const own = r.clips[i].own;
      const expected = r.clips[i].shows;
      // a step shows its own clip whenever the device holds it
      if (r.layers.some((l) => l.clip === own) && expected !== own)
        out.push(
          `step ${n} shows ${expected}, though its own ${own} is in the device`,
        );
      if (!r.layers.some((l) => l.clip === expected))
        out.push(
          `step ${n} shows ${expected || "nothing"}, which the device does not hold`,
        );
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
        shown[0].clip !== expected ||
        shown[0].opacity < 0.99
      )
        out.push(
          `step ${n}: the screen shows ${shown.map((l) => `${l.clip} at ${l.opacity.toFixed(2)}`).join(", ") || "nothing"}, not ${expected} alone`,
        );
      for (const l of r.layers)
        if (l.playing && l.clip !== expected)
          out.push(`step ${n}: the hidden ${l.clip} recording plays`);
      if (r.layers.some((l) => l.playing)) played += 1;
      if (!r.control) out.push(`step ${n}: the device has no control`);
    }
    // the first steps of a clip that are reached play it (motion on, no Save-Data)
    const edges = await page.evaluate(readEdges, band(width).margin);
    out.push(...edges.out);
    console.info(
      `P4 ${EDITION} ${view.name}: read ${steps} steps, ${read} active positions, ${played} with the shown screen playing, ${edges.read} text edges; ${out.length} findings`,
    );
    expect(read).toBe(5);
    expect(edges.read, "text edges read").toBe(10);
    expect(played, "positions where the shown recording plays").toBeGreaterThan(
      0,
    );
    expect(out).toEqual([]);
    await context.close();
  });

test(`P4 ${EDITION} iPhone 393: the steps stack, one equal centred device per recorded step, text on the margin`, async ({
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
        const b = d.getBoundingClientRect();
        return { width: b.width, centre: b.left + b.width / 2 };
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
  const widths = r.devices.map((d) => d.width);
  // one device per step with a screen: as many as the sticky device's screens
  if (r.devices.length !== r.layers)
    out.push(
      `${r.devices.length} devices, not one per step screen (${r.layers})`,
    );
  if (widths.length && Math.max(...widths) - Math.min(...widths) > 0.5)
    out.push(`devices differ in width (${widths.join(", ")})`);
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
    `P4 ${EDITION} iPhone 393: read ${r.steps} steps, ${r.devices.length} devices, ${edges.read} text edges; ${out.length} findings`,
  );
  expect(r.steps).toBe(5);
  expect(r.devices.length, "devices read").toBeGreaterThan(0);
  expect(edges.read, "text edges read").toBe(10);
  expect(out).toEqual([]);
  await context.close();
});
