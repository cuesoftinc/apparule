// The favicon, the apple-touch icon and icon.svg are what scripts/generate-brand-assets.mjs drew from public/brand/mark.svg, and every other copy of the mark carries its ring and a.
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it } from "vitest";

const read = (path: string) => readFileSync(resolve(path));
const sha = (path: string) =>
  createHash("sha256").update(read(path)).digest("hex");
const manifest = JSON.parse(
  read("scripts/brand-assets.manifest.json").toString(),
) as { inputs: Record<string, string>; outputs: Record<string, string> };
const pathsOf = (file: string) =>
  [
    ...read(file)
      .toString()
      .matchAll(/<path\b[^>]*?\sd="([^"]+)"/g),
  ].map((m) => m[1]);
const [RING, A] = pathsOf("public/brand/mark.svg");
const LETTERS = pathsOf("public/brand/wordmark-light.svg")[2];
const MOBILE = "../mobile/flutter/assets/brand/src";

describe("the brand assets", () => {
  it("record the script and the mark they were drawn from", () => {
    expect(Object.keys(manifest.inputs)).toEqual([
      "scripts/generate-brand-assets.mjs",
      "public/brand/mark.svg",
    ]);
    expect(Object.keys(manifest.outputs).sort()).toEqual([
      "src/app/apple-icon.png",
      "src/app/favicon.ico",
      "src/app/icon.svg",
    ]);
  });

  it.each(Object.entries({ ...manifest.inputs, ...manifest.outputs }))(
    "%s is the file of the last run",
    (file, hash) => {
      expect(
        sha(file),
        `${file} changed: rerun scripts/generate-brand-assets.mjs`,
      ).toBe(hash);
    },
  );

  it("icon.svg draws the ring and the a of public/brand/mark.svg", () => {
    expect(pathsOf("public/brand/mark.svg")).toHaveLength(2);
    expect(
      pathsOf("src/app/icon.svg"),
      "src/app/icon.svg is not public/brand/mark.svg: rerun scripts/generate-brand-assets.mjs",
    ).toEqual([RING, A, A]);
  });

  it("the apple-touch icon is a 180 px PNG", () => {
    const png = read("src/app/apple-icon.png");
    expect(png.subarray(1, 4).toString()).toBe("PNG");
    expect([png.readUInt32BE(16), png.readUInt32BE(20)]).toEqual([180, 180]);
  });
});

describe("every copy of the mark", () => {
  it.each([
    "mark",
    "mark-dark",
    "wordmark-light",
    "wordmark-dark",
    "wordmark-mono",
  ])("mobile %s.svg is the web file", (name) => {
    expect(
      read(`${MOBILE}/${name}.svg`).equals(read(`public/brand/${name}.svg`)),
      `${MOBILE}/${name}.svg and public/brand/${name}.svg differ: change both`,
    ).toBe(true);
  });

  it.each([
    ["public/brand/mark-dark.svg", [RING, A]],
    ["public/brand/wordmark-light.svg", [RING, A, LETTERS]],
    ["public/brand/wordmark-dark.svg", [RING, A, LETTERS]],
    ["public/brand/wordmark-mono.svg", [RING, A, LETTERS]],
    [`${MOBILE}/mark-ring.svg`, [RING]],
    [`${MOBILE}/mark-a.svg`, [A]],
    ["../mobile/flutter/ios/Runner/AppIcon.icon/Assets/ring.svg", [RING]],
    ["../mobile/flutter/ios/Runner/AppIcon.icon/Assets/letter.svg", [A]],
  ])("%s carries the mark's paths", (file, paths) => {
    expect(pathsOf(file), `${file} is not public/brand/mark.svg`).toEqual(
      paths,
    );
  });

  it("the social card leads with the wordmark", () => {
    expect(pathsOf("public/brand/social-card.svg").slice(0, 3)).toEqual([
      RING,
      A,
      LETTERS,
    ]);
  });
});
