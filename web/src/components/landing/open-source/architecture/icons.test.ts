// The illustration set: every component on the map has its own drawing in Light and Dark, drawn by the generator
// (scripts/generate-architecture-icons.mjs), in the landing's colours, with no vendor art, text or bitmap in it.
import { execFileSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it } from "vitest";
import { NODES, iconSrc, type IconKind } from "./services";

const WEB = process.cwd();
const file = (kind: IconKind, dark: boolean) =>
  resolve(WEB, "public", iconSrc(kind, dark).replace(/^\//, ""));

// The landing tokens (src/design/landing-tokens.css) and the generator's mixes of them.
const TOKENS = new Set([
  "#ece9fd",
  "#a296f4",
  "#6d5be8",
  "#ffffff",
  "#dde2eb",
  "#b9c2d2",
  "#5a6478",
  "#1e2433",
  "#eef1f6",
  "#aeb8cb",
  "#56627c",
  "#3a4358",
  "#342f66",
  "#0e1220",
]);
const MIXES = new Set(["#8879ee", "#cbc4f9"]);

const KINDS = [...new Set(NODES.map((n) => n.icon))];

describe("architecture illustrations", () => {
  it("has a Light and a Dark drawing for every kind of component on the map", () => {
    expect(KINDS.length).toBeGreaterThanOrEqual(11);
    for (const kind of KINDS)
      for (const dark of [false, true])
        expect(
          existsSync(file(kind, dark)),
          `${kind} ${dark ? "dark" : "light"}`,
        ).toBe(true);
  });

  it("gives each kind its own drawing, and Dark differs from Light", () => {
    const seen = new Map<string, string>();
    for (const kind of KINDS) {
      const light = readFileSync(file(kind, false), "utf8");
      const dark = readFileSync(file(kind, true), "utf8");
      expect(dark).not.toBe(light);
      const shape = light.replace(/#[0-9a-f]{6}/gi, "");
      expect(
        seen.has(shape),
        `${kind} draws the same as ${seen.get(shape)}`,
      ).toBe(false);
      seen.set(shape, kind);
    }
  });

  it("is vector only, in the landing's colours, with no text, bitmap, script or vendor name", () => {
    for (const kind of KINDS)
      for (const dark of [false, true]) {
        const svg = readFileSync(file(kind, dark), "utf8");
        expect(svg.startsWith("<svg ")).toBe(true);
        expect(svg).toContain('viewBox="0 0 96 96"');
        expect(svg).not.toMatch(/<(text|image|script|foreignObject)\b/);
        expect(svg).not.toMatch(/href=/);
        expect(svg.toLowerCase()).not.toMatch(
          /google|gcp|aws|amazon|azure|postgres|redis|kafka|stripe|paystack|brevo|firebase|flutter|next\.js/,
        );
        const colours = svg.match(/#[0-9a-f]{6}/gi) ?? [];
        expect(colours.length).toBeGreaterThan(3);
        for (const c of colours)
          expect(
            TOKENS.has(c.toLowerCase()) || MIXES.has(c.toLowerCase()),
            `${kind}: ${c}`,
          ).toBe(true);
      }
  });

  it("matches what the generator draws (run `node scripts/generate-architecture-icons.mjs` after a change)", () => {
    const out = execFileSync(
      process.execPath,
      [resolve(WEB, "scripts/generate-architecture-icons.mjs"), "--check"],
      { encoding: "utf8" },
    );
    expect(out).toMatch(/22 checked, 0 stale/);
  });

  it("is declared original work in the asset licences", () => {
    const licences = readFileSync(
      resolve(WEB, "public/landing/architecture/ASSET-LICENSES.md"),
      "utf8",
    );
    expect(licences).toMatch(/original/i);
    for (const kind of KINDS) expect(licences).toContain(`${kind}.svg`);
  });
});
