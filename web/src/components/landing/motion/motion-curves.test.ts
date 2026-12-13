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

// Safari resizes its viewport units as its toolbar moves mid-scroll; every screen height on the landing comes from the
// frozen --ln-lvh and --ln-svh instead (motion/viewport.ts), so nothing changes height while the page scrolls.
describe("landing screen heights", () => {
  it("no live viewport unit sizes anything that scrolls", () => {
    const LIVE =
      /\b\d+(?:\.\d+)?(?:lvh|svh|dvh)\b|\bh-screen\b|\bmin-h-screen\b|\b(?:min-)?h-(?:lvh|svh|dvh)\b/;
    const ALLOWED = [
      /^LandingPage\.tsx/, // the page wrapper: content is always taller than a screen
      /^PublicPage\.tsx/,
      /^EventPictures\.tsx/, // the picture viewer, a fixed overlay that does not scroll
      /^motion\/viewport\.ts/, // the probes that measure the units
      /^open-source\//,
    ];
    const bad: string[] = [];
    for (const file of files(ROOT)) {
      const rel = file.slice(ROOT.length + 1);
      if (ALLOWED.some((a) => a.test(rel))) continue;
      readFileSync(file, "utf8")
        .split("\n")
        .forEach((line, i) => {
          const code = line.replace(/\/\/.*$|\/\*.*?\*\/|^\s*\*.*$/g, "");
          if (LIVE.test(code)) bad.push(`${rel}:${i + 1}: ${line.trim()}`);
        });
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
