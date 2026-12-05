import { describe, expect, it } from "vitest";
import {
  ALL_MONTHS,
  FASHION_EVENTS,
  MONTH_NAMES,
  CROSSFADE_SPAN,
  CROSSFADE_START,
  DEFAULT_FEET_Y,
  KEY_STRENGTH_MAX,
  SHADOW_SHIFT_MAX,
  NEUTRAL_ANCHOR,
  NEUTRAL_GRADE,
  NEUTRAL_LOOK,
  SHADOW_OPACITY_DARK,
  SHADOW_OPACITY_LIGHT,
  WALKER_ANCHORS,
  WALKER_GRADES,
  WALKER_LOOKS,
  crossfade,
  crossfadePair,
  dateLine,
  eventLocation,
  formatEdition,
  groupByMonth,
  eventSlug,
  blendAnchors,
  monthOf,
  shadowOpacity,
  shadowShift,
  slideshowEvents,
  todayIso,
  walkerAnchor,
  walkerGrade,
  walkerLook,
  type FashionEvent,
} from "./fashion-events";

const TODAY = "2026-12-04";
const START = monthOf(TODAY);
const COPY_BANS = /partner|official|endorsed|sponsor/i;
const HELD_BACK =
  /canex|noir fashion week|african fashion week ottawa|source textile|nigeriatex/i;
const LINK_LABELS = ["Organiser Site", "Organiser Profile", "Event Page"];

function copyOf(event: (typeof FASHION_EVENTS)[number]): string {
  return [
    event.name,
    event.city,
    event.region,
    event.country,
    event.kind,
    eventLocation(event),
    event.linkLabel,
    dateLine(event, TODAY),
  ].join(" ");
}

describe("fashion events data", () => {
  it("holds the 26 confirmed events", () => {
    expect(FASHION_EVENTS).toHaveLength(26);
  });

  it("gives every event an https link and a valid typical month", () => {
    for (const event of FASHION_EVENTS) {
      const url = new URL(event.linkUrl);
      expect(url.protocol, event.name).toBe("https:");
      expect(url.hostname, event.name).toContain(".");
      expect(ALL_MONTHS, event.name).toContain(event.month);
    }
    expect(MONTH_NAMES).toHaveLength(12);
  });

  it("has no duplicate names or links", () => {
    const names = FASHION_EVENTS.map((event) => event.name.toLowerCase());
    expect(new Set(names).size).toBe(names.length);
    const urls = FASHION_EVENTS.map((event) => event.linkUrl);
    expect(new Set(urls).size).toBe(urls.length);
  });

  it("keeps every field filled", () => {
    for (const event of FASHION_EVENTS) {
      for (const value of [
        event.name,
        event.city,
        event.region,
        event.country,
        event.kind,
        dateLine(event, TODAY),
      ]) {
        expect(value.trim(), event.name).not.toBe("");
      }
    }
  });

  it("keeps each date line short and in one of the four forms", () => {
    for (const today of ["2026-12-04", "2026-06-15", "2027-04-22"]) {
      for (const event of FASHION_EVENTS) {
        const line = dateLine(event, today);
        expect(line.length, event.name).toBeLessThanOrEqual(36);
        expect(line, event.name).toMatch(
          /^(On now|Next edition|Latest edition|Typically) /,
        );
      }
    }
  });

  it("puts no brackets in a date line or a heading", () => {
    for (const event of FASHION_EVENTS) {
      expect(dateLine(event, TODAY), event.name).not.toMatch(/[()[\]]/);
      expect(event.name, event.name).not.toMatch(/[()[\]]/);
    }
  });

  it("uses only the three link labels", () => {
    for (const event of FASHION_EVENTS) {
      expect(LINK_LABELS, event.name).toContain(event.linkLabel);
    }
  });

  it("never says partner, official, endorsed or sponsor in shown copy", () => {
    for (const event of FASHION_EVENTS) {
      expect(copyOf(event), event.name).not.toMatch(COPY_BANS);
    }
  });

  it("lists no trade fairs, awards nights or held-back events", () => {
    for (const event of FASHION_EVENTS) {
      expect(event.kind as string, event.name).not.toMatch(
        /trade|awards|conference/i,
      );
      expect(event.name, event.name).not.toMatch(HELD_BACK);
    }
  });

  it("names the country outside Nigeria", () => {
    const find = (name: string) => FASHION_EVENTS.find((e) => e.name === name)!;
    expect(eventLocation(find("Africa Fashion Week London"))).toBe(
      "London, United Kingdom",
    );
    expect(eventLocation(find("Dakar Fashion Week"))).toBe("Dakar, Senegal");
    expect(eventLocation(find("Accra Fashion Week"))).toBe("Accra, Ghana");
    expect(eventLocation(find("Lagos Fashion Week"))).toBe("Lagos");
  });

  it("counts months from the current month and wraps", () => {
    const months = (today: string) =>
      groupByMonth(FASHION_EVENTS, monthOf(today)).map((g) => g.month);
    expect(months(TODAY)).toEqual([12, 3, 4, 5, 6, 8, 9, 10, 11]);
    expect(months("2026-06-15")).toEqual([6, 8, 9, 10, 11, 12, 3, 4, 5]);
  });

  it("keeps every event once and row order inside a month", () => {
    const groups = groupByMonth(FASHION_EVENTS, START);
    expect(groups.reduce((n, g) => n + g.events.length, 0)).toBe(
      FASHION_EVENTS.length,
    );
    for (const group of groups) {
      expect(group.name).toBe(MONTH_NAMES[group.month - 1]);
      const order = group.events.map((e) => FASHION_EVENTS.indexOf(e));
      expect(order).toEqual([...order].sort((a, b) => a - b));
    }
  });
  it("stores structured editions and no stored date line", () => {
    const iso = /^\d{4}-\d{2}(-\d{2})?$/;
    for (const event of FASHION_EVENTS) {
      expect("dateLine" in event, event.name).toBe(false);
      for (const edition of [event.next, event.latest]) {
        if (!edition) continue;
        expect(edition.start, event.name).toMatch(iso);
        expect(edition.end, event.name).toMatch(iso);
        expect(edition.start.length, event.name).toBe(edition.end.length);
        expect(edition.end >= edition.start, event.name).toBe(true);
      }
    }
  });

  it("drops Carnival Calabar and keeps Edo Carnival", () => {
    const names = FASHION_EVENTS.map((e) => e.name);
    expect(names).not.toContain("Carnival Calabar");
    expect(names).toContain("Edo Carnival");
  });
});

const find = (name: string): FashionEvent =>
  FASHION_EVENTS.find((e) => e.name === name)!;

describe("formatEdition", () => {
  it("writes each range form", () => {
    expect(formatEdition({ start: "2026-03-28", end: "2026-03-28" })).toBe(
      "28 Mar 2026",
    );
    expect(formatEdition({ start: "2026-04-09", end: "2026-04-12" })).toBe(
      "9 to 12 Apr 2026",
    );
    expect(formatEdition({ start: "2026-10-28", end: "2026-11-01" })).toBe(
      "28 Oct to 1 Nov 2026",
    );
    expect(formatEdition({ start: "2026-12-28", end: "2027-01-02" })).toBe(
      "28 Dec 2026 to 2 Jan 2027",
    );
    expect(formatEdition({ start: "2025-04", end: "2025-04" })).toBe(
      "Apr 2025",
    );
    expect(formatEdition({ start: "2026-12", end: "2027-01" })).toBe(
      "Dec 2026 to Jan 2027",
    );
  });
});

describe("dateLine", () => {
  it("reads the three cases on 4 Dec 2026", () => {
    expect(dateLine(find("Dakar Fashion Week"), TODAY)).toBe(
      "On now 1 to 6 Dec 2026",
    );
    expect(dateLine(find("African Fashion Week Miami"), TODAY)).toBe(
      "Next edition 6 Dec 2026",
    );
    expect(dateLine(find("Africa Fashion Week Nigeria"), TODAY)).toBe(
      "Next edition 12 to 13 Dec 2026",
    );
    expect(dateLine(find("Edo Carnival"), TODAY)).toBe(
      "Next edition 13 to 26 Dec 2026",
    );
    expect(dateLine(find("Lagos Fashion Week"), TODAY)).toBe(
      "Latest edition 28 Oct to 1 Nov 2026",
    );
    expect(dateLine(find("Accra Fashion Week"), TODAY)).toBe(
      "Latest edition 16 to 21 Dec 2025",
    );
    expect(dateLine(find("Uyo Fashion Week"), TODAY)).toBe(
      "Latest edition May 2026",
    );
  });

  it("flips from Next to On now to Latest as the dates cross", () => {
    const dakar = find("Dakar Fashion Week");
    expect(dateLine(dakar, "2026-11-30")).toBe("Next edition 1 to 6 Dec 2026");
    expect(dateLine(dakar, "2026-12-01")).toBe("On now 1 to 6 Dec 2026");
    expect(dateLine(dakar, "2026-12-06")).toBe("On now 1 to 6 Dec 2026");
    expect(dateLine(dakar, "2026-12-07")).toBe(
      "Latest edition 1 to 6 Dec 2026",
    );
  });

  it("crosses a month-only edition at the end of its month", () => {
    const uyo = find("Uyo Fashion Week");
    expect(dateLine(uyo, "2026-04-30")).toBe("Next edition May 2026");
    expect(dateLine(uyo, "2026-05-31")).toBe("On now May 2026");
    expect(dateLine(uyo, "2026-06-01")).toBe("Latest edition May 2026");
  });

  it("prefers the current or upcoming edition over the latest", () => {
    const sa = find("The Week of Fashion South Africa");
    expect(dateLine(sa, TODAY)).toBe("Next edition 21 to 24 Apr 2027");
    expect(dateLine(sa, "2027-04-22")).toBe("On now 21 to 24 Apr 2027");
    expect(dateLine(sa, "2027-04-25")).toBe("Latest edition 21 to 24 Apr 2027");
    expect(dateLine(sa, "2026-04-10")).toBe("On now Apr 2026");
  });

  it("falls back to the typical month when no edition is confirmed", () => {
    expect(dateLine(find("Coal City Fashion Experience"), TODAY)).toBe(
      "Typically June",
    );
  });
});

describe("MAFEST", () => {
  it("shows May, Asaba and the latest edition only", () => {
    const mafest = find("MAFEST");
    expect(mafest.month).toBe(5);
    expect(mafest.city).toBe("Asaba");
    expect(mafest.latest).toEqual({ start: "2025-05", end: "2025-05" });
    expect(mafest.next).toBeNull();
    expect(dateLine(mafest, TODAY)).toBe("Latest edition May 2025");
    expect(
      groupByMonth(FASHION_EVENTS, START)
        .find((g) => g.month === 5)!
        .events.map((e) => e.name),
    ).toEqual(["Epic Fashion Week", "Uyo Fashion Week", "MAFEST"]);
  });
});

describe("slideshow order and asset names", () => {
  it("starts at today's month, keeps every event once and wraps", () => {
    const order = slideshowEvents(TODAY);
    expect(order).toHaveLength(FASHION_EVENTS.length);
    expect(new Set(order).size).toBe(order.length);
    expect(order.map((e) => e.month)).toEqual(
      [...order.map((e) => e.month)].sort(
        (a, b) => ((a - START + 12) % 12) - ((b - START + 12) % 12),
      ),
    );
    expect(order[0].month).toBe(12);
    expect(slideshowEvents("2026-06-15")[0].month).toBe(6);
  });

  it("names pictures by a lowercase hyphen slug", () => {
    expect(eventSlug("The Week of Fashion South Africa")).toBe(
      "the-week-of-fashion-south-africa",
    );
    expect(eventSlug("AFFEST")).toBe("affest");
    expect(eventSlug("GTCO Fashion Weekend")).toBe("gtco-fashion-weekend");
  });
});

describe("walker grades", () => {
  const SHAPE =
    /^blur\((\d\.\d\d)px\) brightness\((\d\.\d\d)\) contrast\((\d\.\d\d)\) saturate\((\d\.\d\d)\) sepia\((\d\.\d\d)\)$/;

  it("gives every event one grade and no grade without an event", () => {
    const slugs = FASHION_EVENTS.map((e) => eventSlug(e.name)).sort();
    expect(Object.keys(WALKER_GRADES).sort()).toEqual(slugs);
    expect(slugs).toHaveLength(26);
  });

  it("keeps each grade gentle and in one filter list so grades blend", () => {
    for (const [slug, grade] of Object.entries(WALKER_GRADES)) {
      const match = SHAPE.exec(grade);
      expect(match, slug).not.toBeNull();
      const [, blur, brightness, contrast, saturate, sepia] =
        match!.map(Number);
      // her brightness is fitted on the render to the venue's lit surfaces (e2e/walker-look.spec.ts), so it runs from the darkest hall to the brightest floor; 1.15 is the fit's ceiling, past which her cream cloth clips and loses its texture (measured at Accra); 2px is the softening Toronto's clean picture needs, 1.5 left WebKit at phone 1.28 times its noise
      expect(blur, slug).toBeLessThanOrEqual(2);
      expect(brightness, slug).toBeGreaterThanOrEqual(0.55);
      expect(brightness, slug).toBeLessThanOrEqual(1.15);
      expect(contrast, slug).toBeGreaterThanOrEqual(0.95);
      expect(contrast, slug).toBeLessThanOrEqual(1.1);
      expect(saturate, slug).toBeGreaterThanOrEqual(0.9);
      expect(saturate, slug).toBeLessThanOrEqual(1.1);
      expect(sepia, slug).toBeLessThanOrEqual(0.25);
    }
    expect(SHAPE.test(NEUTRAL_GRADE)).toBe(true);
  });

  it("looks a grade up by event name and falls back to neutral", () => {
    expect(walkerGrade("Nigeria Fashion Week")).toBe(
      WALKER_GRADES["nigeria-fashion-week"],
    );
    expect(walkerGrade("Unknown Week")).toBe(NEUTRAL_GRADE);
  });
});

describe("walker anchors", () => {
  it("gives every event one anchor and no anchor without an event", () => {
    const slugs = FASHION_EVENTS.map((e) => eventSlug(e.name)).sort();
    expect(Object.keys(WALKER_ANCHORS).sort()).toEqual(slugs);
  });

  it("keeps each axis inside the picture's middle and each floor luminance in range", () => {
    for (const [slug, { x, feetY, floorLuma }] of Object.entries(
      WALKER_ANCHORS,
    )) {
      expect(feetY, slug).toBeGreaterThanOrEqual(78);
      expect(feetY, slug).toBeLessThanOrEqual(DEFAULT_FEET_Y);
      expect(x, slug).toBeGreaterThan(35);
      expect(x, slug).toBeLessThan(65);
      expect(floorLuma, slug).toBeGreaterThanOrEqual(0);
      expect(floorLuma, slug).toBeLessThanOrEqual(255);
    }
    expect(
      new Set(Object.values(WALKER_ANCHORS).map((a) => a.x)).size,
    ).toBeGreaterThan(15);
    // The feet lines are read from an overlay of each 16:9 still (the values
    // in WALKER_ANCHORS are the record): 21 runways run off the bottom of the
    // picture, so her feet stand on the default line; only these five end above
    // it, so their line is their own. The set of five and the five distinct
    // lines are pinned here.
    const own = Object.entries(WALKER_ANCHORS)
      .filter(([, a]) => a.feetY !== DEFAULT_FEET_Y)
      .map(([slug]) => slug)
      .sort();
    expect(own).toEqual(
      [
        "accra-fashion-week",
        "africa-fashion-up",
        "african-fashion-week-toronto",
        "edo-carnival",
        "soweto-fashion-week",
      ].sort(),
    );
    expect(
      [...new Set(Object.values(WALKER_ANCHORS).map((a) => a.feetY))].sort(),
    ).toEqual([86, 86.5, 87, 87.5, 88]);
  });

  it("looks an anchor up by event name and falls back to the centre line", () => {
    expect(walkerAnchor("Africa Fashion Up")).toEqual(
      WALKER_ANCHORS["africa-fashion-up"],
    );
    expect(walkerAnchor("Unknown Week")).toEqual(NEUTRAL_ANCHOR);
  });

  it("makes the shadow strongest on dark floors and gentle on light ones", () => {
    expect(shadowOpacity(0)).toBe(SHADOW_OPACITY_DARK);
    expect(shadowOpacity(255)).toBe(SHADOW_OPACITY_LIGHT);
    expect(shadowOpacity(-40)).toBe(SHADOW_OPACITY_DARK);
    expect(shadowOpacity(300)).toBe(SHADOW_OPACITY_LIGHT);
    expect(shadowOpacity(18)).toBeGreaterThan(shadowOpacity(120));
    expect(shadowOpacity(120)).toBeGreaterThan(shadowOpacity(220));
    expect(shadowOpacity(18)).toBeGreaterThan(0.5);
    expect(shadowOpacity(220)).toBeGreaterThanOrEqual(0.34);
    expect(shadowOpacity(178)).toBeGreaterThanOrEqual(0.34);
  });

  it("never lets the shadow fall below 0.34 on any event's floor", () => {
    for (const [slug, { floorLuma }] of Object.entries(WALKER_ANCHORS)) {
      expect(shadowOpacity(floorLuma), slug).toBeGreaterThanOrEqual(0.34);
    }
    expect(SHADOW_OPACITY_LIGHT).toBeGreaterThanOrEqual(0.34);
  });

  it("blends neighbouring anchors only while their pictures cross-fade", () => {
    const anchors = [
      { x: 40, feetY: 80, floorLuma: 20 },
      { x: 60, feetY: 88, floorLuma: 220 },
      { x: 50, feetY: 84, floorLuma: 100 },
    ];
    const mid = CROSSFADE_START + CROSSFADE_SPAN / 2;
    expect(blendAnchors(0, anchors)).toEqual(anchors[0]);
    expect(blendAnchors(CROSSFADE_START - 0.02, anchors)).toEqual(anchors[0]);
    const half = blendAnchors(mid, anchors);
    expect(half.x).toBeCloseTo(50, 6);
    expect(half.feetY).toBeCloseTo(84, 6);
    expect(half.floorLuma).toBeCloseTo(120, 6);
    expect(
      blendAnchors(CROSSFADE_START + CROSSFADE_SPAN + 0.02, anchors),
    ).toEqual(anchors[1]);
    expect(blendAnchors(1, anchors)).toEqual(anchors[1]);
    expect(blendAnchors(2, anchors)).toEqual(anchors[2]);
    expect(blendAnchors(-1, anchors)).toEqual(anchors[0]);
    expect(blendAnchors(9, anchors)).toEqual(anchors[2]);
    expect(blendAnchors(0.5, [])).toEqual(NEUTRAL_ANCHOR);
  });

  it("moves the feet line with the same weight as x during the cross-fade", () => {
    const anchors = [
      { x: 40, feetY: 80, floorLuma: 0 },
      { x: 60, feetY: 90, floorLuma: 0 },
    ];
    for (const t of [0.44, 0.48, 0.5, 0.54, 0.57]) {
      const at = blendAnchors(t, anchors);
      const w = (at.x - 40) / 20;
      expect(at.feetY).toBeCloseTo(80 + 10 * w, 6);
      expect(w).toBeGreaterThan(0);
      expect(w).toBeLessThan(1);
    }
  });
});

describe("walker looks", () => {
  it("gives every event one look and no look without an event", () => {
    const slugs = FASHION_EVENTS.map((e) => eventSlug(e.name)).sort();
    expect(Object.keys(WALKER_LOOKS).sort()).toEqual(slugs);
  });

  it("looks a look up by event name and falls back to neutral", () => {
    expect(walkerLook("Epic Fashion Week")).toBe(
      WALKER_LOOKS["epic-fashion-week"],
    );
    expect(walkerLook("Unknown Week")).toBe(NEUTRAL_LOOK);
    expect(NEUTRAL_LOOK.grain).toBe(0);
    expect(NEUTRAL_LOOK.gloss).toBe(0);
  });

  it("gives every event its own key light direction and warmth", () => {
    for (const [slug, { light }] of Object.entries(WALKER_LOOKS)) {
      expect(light.angle, slug).toBeGreaterThanOrEqual(0);
      expect(light.angle, slug).toBeLessThan(360);
      expect(light.strength, slug).toBeGreaterThan(0);
      expect(light.strength, slug).toBeLessThanOrEqual(KEY_STRENGTH_MAX);
    }
    expect(
      new Set(Object.values(WALKER_LOOKS).map((l) => l.light.angle)).size,
    ).toBeGreaterThan(4);
    expect(
      new Set(Object.values(WALKER_LOOKS).map((l) => l.grade.brightness)).size,
    ).toBeGreaterThan(8);
  });

  it("drops her shadow away from the key light: right for a light from the left, left for one from the right, none for one from above", () => {
    const light = (angle: number, strength = KEY_STRENGTH_MAX) => ({
      ...WALKER_LOOKS.mafest.light,
      angle,
      strength,
    });
    expect(shadowShift(light(90))).toBeCloseTo(-SHADOW_SHIFT_MAX, 9);
    expect(shadowShift(light(270))).toBeCloseTo(SHADOW_SHIFT_MAX, 9);
    expect(shadowShift(light(0))).toBeCloseTo(0, 9);
    expect(shadowShift(light(180))).toBeCloseTo(0, 9);
    expect(shadowShift(light(90, KEY_STRENGTH_MAX / 2))).toBeCloseTo(
      -SHADOW_SHIFT_MAX / 2,
      9,
    );
    for (const [slug, look] of Object.entries(WALKER_LOOKS)) {
      expect(Math.abs(shadowShift(look.light)), slug).toBeLessThanOrEqual(
        SHADOW_SHIFT_MAX,
      );
    }
  });

  it("carries no rim: nothing of her edge is lit apart from her own pixels", () => {
    for (const [slug, look] of Object.entries(WALKER_LOOKS)) {
      expect(Object.keys(look).sort(), slug).toEqual(
        ["gloss", "grade", "grain", "grainWide", "light"].sort(),
      );
    }
  });

  it("gives every event the film grain its still lacks, at most 10 levels (the noisiest still is 9), zero where the picture is smooth", () => {
    for (const [slug, { grain }] of Object.entries(WALKER_LOOKS)) {
      expect(grain, slug).toBeGreaterThanOrEqual(0);
      expect(grain, slug).toBeLessThanOrEqual(10);
    }
    expect(
      Object.values(WALKER_LOOKS).filter((l) => l.grain > 0).length,
    ).toBeGreaterThan(8);
  });

  it("reflects the walker only on the glossy runways", () => {
    const glossy = Object.entries(WALKER_LOOKS)
      .filter(([, l]) => l.gloss > 0)
      .map(([slug]) => slug)
      .sort();
    expect(glossy).toEqual(["egbaliganza", "soweto-fashion-week"].sort());
    for (const slug of glossy) {
      expect(WALKER_LOOKS[slug].gloss, slug).toBeLessThanOrEqual(0.5);
    }
  });
});

describe("cross-fade", () => {
  it("holds either side of a short window and eases through it", () => {
    expect(crossfade(0)).toBe(0);
    expect(crossfade(CROSSFADE_START)).toBe(0);
    expect(crossfade(CROSSFADE_START + CROSSFADE_SPAN)).toBe(1);
    expect(crossfade(1)).toBe(1);
    expect(crossfade(CROSSFADE_START + CROSSFADE_SPAN / 2)).toBeCloseTo(0.5, 6);
    expect(crossfade(CROSSFADE_START + CROSSFADE_SPAN / 4)).toBeLessThan(0.25);
    expect(CROSSFADE_SPAN).toBeLessThanOrEqual(0.2);
  });

  it("keeps two venues near equal opacity for under a fifth of the scroll", () => {
    let near = 0;
    const steps = 1000;
    for (let i = 0; i < steps; i++) {
      const w = crossfade(i / steps);
      if (w > 0.3 && w < 0.7) near++;
    }
    expect(near / steps).toBeLessThan(0.08);
  });

  it("pairs each slide with the next and clamps at both ends", () => {
    expect(crossfadePair(0, 5)).toEqual({ from: 0, to: 1, weight: 0 });
    expect(crossfadePair(2.9, 5)).toEqual({ from: 2, to: 3, weight: 1 });
    expect(crossfadePair(4, 5)).toEqual({ from: 3, to: 4, weight: 1 });
    expect(crossfadePair(-3, 5).from).toBe(0);
    expect(crossfadePair(0, 1)).toEqual({ from: 0, to: 0, weight: 0 });
  });
});

describe("todayIso", () => {
  it("reads the calendar date in Lagos", () => {
    expect(todayIso(new Date("2026-12-04T12:00:00Z"))).toBe("2026-12-04");
    expect(todayIso(new Date("2026-12-04T23:30:00Z"))).toBe("2026-12-05");
    expect(todayIso(new Date("2026-12-04T22:59:00Z"))).toBe("2026-12-04");
  });
});
