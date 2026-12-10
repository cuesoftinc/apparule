// @vitest-environment node
// The demo pool's WebP variants are what scripts/generate-demo-image-variants.mjs wrote from the committed outfit-*.jpg files, at the widths the loader serves.
import { createHash } from "node:crypto";
import { readdirSync, readFileSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it } from "vitest";
import { VARIANT_WIDTHS } from "./demo-image-loader";

const read = (path: string) => readFileSync(resolve(path));
const sha = (path: string) =>
  createHash("sha256").update(read(path)).digest("hex");
const manifest = JSON.parse(
  read("scripts/demo-image-variants.manifest.json").toString(),
) as { inputs: Record<string, string>; outputs: Record<string, string> };
const demo = readdirSync(resolve("public/demo"));
const pool = demo
  .filter((f) => /^(outfit-[\w-]+|welcome-hero)\.jpg$/.test(f))
  .sort();

describe("the demo image variants", () => {
  it("record the script and every pool image", () => {
    expect(pool.length).toBeGreaterThan(0);
    expect(Object.keys(manifest.inputs)).toEqual([
      "scripts/generate-demo-image-variants.mjs",
      ...pool.map((f) => `public/demo/${f}`),
    ]);
  });

  it("are every pool image at every width the loader serves, and nothing else", () => {
    const expected = pool.flatMap((jpg) =>
      VARIANT_WIDTHS.map(
        (w) => `public/demo/${jpg.replace(/\.jpg$/, "")}.w${w}.webp`,
      ),
    );
    expect(Object.keys(manifest.outputs).sort()).toEqual(expected.sort());
    expect(
      demo
        .filter((f) => f.endsWith(".webp"))
        .map((f) => `public/demo/${f}`)
        .sort(),
    ).toEqual(expected.sort());
  });

  it.each(Object.entries({ ...manifest.inputs, ...manifest.outputs }))(
    "%s is the file of the last run",
    (file, hash) => {
      expect(
        sha(file),
        `${file} changed: rerun scripts/generate-demo-image-variants.mjs`,
      ).toBe(hash);
    },
  );

  it.each(["front", "side", "back"])(
    "body-render-%s.jpg is the app's fixture",
    (view) => {
      const name = `body-render-${view}.jpg`;
      expect(
        read(`public/demo/${name}`).equals(
          read(`../mobile/flutter/assets/seed/dev/demo/${name}`),
        ),
        `public/demo/${name} differs from mobile/flutter/assets/seed/dev/demo/${name}`,
      ).toBe(true);
    },
  );
});
