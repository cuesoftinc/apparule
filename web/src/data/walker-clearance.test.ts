import { describe, expect, it } from "vitest";
import { CAPTION_GAP_PX } from "./caption-clearance";
import {
  EDGE_MARGIN_PX,
  PILL_GAP_PX,
  figureRect,
  pillLift,
  walkerXRange,
  type Rect,
} from "./walker-clearance";

/** A walker box `w` px wide (9:16) whose centre is at `centreX` px and whose top is at `top`. */
function box(centreX: number, top: number, w: number): Rect {
  return {
    left: centreX - w / 2,
    right: centreX + w / 2,
    top,
    bottom: top + (w * 16) / 9,
  };
}

describe("the figure stays inside the stage's sides", () => {
  it.each([
    [390, 272],
    [390, 300],
    [744, 380],
    [834, 380],
    [1024, 432],
    [1440, 500],
  ])(
    "at the ends of the range on a %i px stage with a %i px box",
    (stage, w) => {
      const range = walkerXRange(stage, w);
      const atMin = figureRect(box((range.min / 100) * stage, 0, w));
      const atMax = figureRect(box((range.max / 100) * stage, 0, w));
      expect(atMin.left).toBeCloseTo(EDGE_MARGIN_PX, 6);
      expect(atMax.right).toBeCloseTo(stage - EDGE_MARGIN_PX, 6);
      expect(range.min).toBeLessThan(range.max);
    },
  );

  it("leaves a centred figure alone and pulls an off-edge one back", () => {
    const range = walkerXRange(390, 280);
    expect(range.min).toBeLessThan(50);
    expect(range.max).toBeGreaterThan(50);
    // a centre at 92% of 390 px with a 280 px box puts the figure past the right side
    expect(figureRect(box(0.92 * 390, 0, 280)).right).toBeGreaterThan(390);
    expect(range.max).toBeLessThan(92);
  });
});

describe("the figure keeps its gap from the pills", () => {
  const pill: Rect = { left: 700, top: 600, right: 900, bottom: 640 };
  const figure = (right: number, bottom: number): Rect => ({
    left: right - 140,
    right,
    top: bottom - 500,
    bottom,
  });

  it("asks for nothing when the figure is a gap clear, above or to the side", () => {
    expect(pillLift(figure(800, pill.top - PILL_GAP_PX), [pill])).toBe(0);
    expect(pillLift(figure(700 - PILL_GAP_PX, 640), [pill])).toBe(0);
    expect(pillLift(figure(500, 700), [pill])).toBe(0);
  });

  it("lifts a figure above the pill by what it is short of the gap", () => {
    expect(pillLift(figure(800, pill.top - 16), [pill])).toBeCloseTo(
      PILL_GAP_PX - 16,
      6,
    );
    expect(pillLift(figure(800, pill.top), [pill])).toBeCloseTo(PILL_GAP_PX, 6);
  });

  it("is continuous in the figure's side: the room shrinks along a quarter circle", () => {
    let last = Infinity;
    for (let dx = 0; dx <= PILL_GAP_PX; dx += 1) {
      const lift = pillLift(figure(700 - dx, pill.top), [pill]);
      expect(lift).toBeLessThanOrEqual(last + 1e-9);
      last = lift;
      const gapAfter = Math.hypot(dx, lift);
      expect(gapAfter).toBeGreaterThanOrEqual(PILL_GAP_PX - 1e-6);
    }
    expect(last).toBeCloseTo(0, 6);
  });

  it("lifts clear of the nearest of several pills and ignores a pill at the stage's top", () => {
    const high: Rect = { left: 20, top: 20, right: 150, bottom: 50 };
    const near: Rect = { left: 700, top: 620, right: 760, bottom: 650 };
    expect(pillLift(figure(800, 640), [high, pill, near])).toBeCloseTo(
      640 - (pill.top - PILL_GAP_PX),
      6,
    );
    expect(pillLift(figure(800, 640), [high])).toBe(0);
  });

  it("uses the caption's gap", () => {
    expect(PILL_GAP_PX).toBe(CAPTION_GAP_PX);
  });
});
