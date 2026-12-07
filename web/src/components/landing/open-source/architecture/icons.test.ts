// @vitest-environment node
// The illustration set: every component on the map has its own drawing in Light and Dark, drawn by the generator
// (scripts/generate-architecture-icons.mjs), in the landing's colours, with no vendor art, text or bitmap in it.
import { execFileSync } from "node:child_process";
import { createRequire } from "node:module";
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

  // The rim of every drawing stands off its tile (3:1, as a graphic must) along most of its outline, in both themes; a
  // drawing in pale neutrals on the white tile washes out and fails here.
  it("keeps each silhouette at 3:1 against its tile in Light and Dark", async () => {
    const sharp = createRequire(resolve(WEB, "package.json"))(
      "sharp",
    ) as (typeof import("sharp"))["default"];
    const lum = ([r, g, b]: number[]) => {
      const ch = (v: number) => {
        const s = v / 255;
        return s <= 0.03928 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4;
      };
      return 0.2126 * ch(r) + 0.7152 * ch(g) + 0.0722 * ch(b);
    };
    const ratio = (a: number, b: number) =>
      (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05);
    // The tile each theme draws the illustration on (the map's tile cap).
    const tiles = { light: [255, 255, 255], dark: [0x2c, 0x34, 0x47] };
    const N = 192;
    let measured = 0;
    for (const kind of KINDS)
      for (const dark of [false, true]) {
        const bg = dark ? tiles.dark : tiles.light;
        const { data } = await sharp(readFileSync(file(kind, dark)), {
          density: 144,
        })
          .resize(N, N)
          .ensureAlpha()
          .raw()
          .toBuffer({ resolveWithObject: true });
        const alpha = (x: number, y: number) =>
          x < 0 || y < 0 || x >= N || y >= N
            ? 0
            : data[(y * N + x) * 4 + 3] / 255;
        let edge = 0;
        let strong = 0;
        for (let y = 0; y < N; y++)
          for (let x = 0; x < N; x++) {
            if (alpha(x, y) < 0.6) continue;
            const inner =
              alpha(x - 1, y) >= 0.6 &&
              alpha(x + 1, y) >= 0.6 &&
              alpha(x, y - 1) >= 0.6 &&
              alpha(x, y + 1) >= 0.6;
            if (inner) continue;
            const i = (y * N + x) * 4;
            const a = data[i + 3] / 255;
            const shown = [0, 1, 2].map(
              (j) => data[i + j] * a + bg[j] * (1 - a),
            );
            edge++;
            if (ratio(lum(shown), lum(bg)) >= 3) strong++;
          }
        expect(edge, `${kind} has an outline`).toBeGreaterThan(200);
        expect(
          strong / edge,
          `${kind} ${dark ? "dark" : "light"}: share of its outline at 3:1`,
        ).toBeGreaterThanOrEqual(0.5);
        measured++;
      }
    expect(measured).toBe(KINDS.length * 2);
  });

  // Postgres and Object storage sit side by side on the map: the database is solid violet, the bucket a pail in the soft
  // neutrals, so they differ in colour as well as shape.
  it("tells the database from the bucket by colour", async () => {
    const sharp = createRequire(resolve(WEB, "package.json"))(
      "sharp",
    ) as (typeof import("sharp"))["default"];
    const violetShare = async (kind: IconKind, dark: boolean) => {
      const { data } = await sharp(readFileSync(file(kind, dark)))
        .resize(96, 96)
        .ensureAlpha()
        .raw()
        .toBuffer({ resolveWithObject: true });
      let n = 0;
      let violet = 0;
      for (let i = 0; i < data.length; i += 4)
        if (data[i + 3] > 200) {
          const hi = Math.max(data[i], data[i + 1], data[i + 2]);
          const lo = Math.min(data[i], data[i + 1], data[i + 2]);
          n++;
          if ((hi - lo) / Math.max(1, hi) > 0.25) violet++;
        }
      expect(n).toBeGreaterThan(500);
      return violet / n;
    };
    for (const dark of [false, true]) {
      const gap =
        (await violetShare("database", dark)) -
        (await violetShare("bucket", dark));
      expect(gap, dark ? "dark" : "light").toBeGreaterThanOrEqual(0.2);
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
