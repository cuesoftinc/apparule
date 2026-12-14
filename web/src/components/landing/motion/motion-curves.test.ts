import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

// Every landing motion glides to where it lands: no curve overshoots and bounces back (owner, 13 Dec 2026).
const ROOT = join(__dirname, "..");

function files(dir: string): string[] {
  return readdirSync(dir, { withFileTypes: true }).flatMap((d) =>
    d.isDirectory()
      ? files(join(dir, d.name))
      : /\.(css|tsx?)$/.test(d.name) && !/\.test\./.test(d.name)
        ? [join(dir, d.name)]
        : [],
  );
}

describe("landing motion curves", () => {
  it("no cubic-bezier or linear() easing overshoots", () => {
    const bad: string[] = [];
    for (const file of files(ROOT)) {
      const text = readFileSync(file, "utf8");
      for (const m of text.matchAll(/cubic-bezier\(([^)]*)\)/g)) {
        const [, y1, , y2] = m[1].split(",").map(Number);
        if (y1 > 1 || y2 > 1 || y1 < 0 || y2 < 0) bad.push(`${file}: ${m[0]}`);
      }
      for (const m of text.matchAll(/linear\(([^)]*)\)/g))
        for (const stop of m[1].split(","))
          if (Number.parseFloat(stop) > 1)
            bad.push(`${file}: linear(${stop.trim()})`);
      if (/ease-snap/.test(text)) bad.push(`${file}: ease-snap`);
    }
    expect(bad).toEqual([]);
  });
});

// A stepwise spring estimate (speed += accel * dt; at += speed * dt) swings back and forth when frames come slowly, as
// they do on a phone in Low Power Mode or while the 3D draws: every spring on the landing takes the exact step.
describe("landing springs", () => {
  it("no spring is stepped by estimate", () => {
    const bad = files(ROOT).filter((file) =>
      /\+=\s*\([^;]*OMEGA\s*\*\s*OMEGA[^;]*\)\s*\*\s*dt/.test(
        readFileSync(file, "utf8"),
      ),
    );
    expect(bad).toEqual([]);
  });
});

// Safari's scroll-driven animations snap back for a few frames around each swipe (owner, 13 Dec 2026: the
// progress bar glitched on an iPhone), so nothing on the landing is driven by a CSS scroll or view timeline.
describe("landing scroll effects", () => {
  it("use no CSS scroll-driven animation", () => {
    const bad = files(ROOT).filter((file) =>
      /animation-timeline|scroll-timeline|view-timeline/.test(
        readFileSync(file, "utf8"),
      ),
    );
    expect(bad).toEqual([]);
  });
});
