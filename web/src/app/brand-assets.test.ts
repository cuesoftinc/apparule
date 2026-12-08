// The favicon and the apple-touch icon are what scripts/generate-brand-assets.mjs drew from src/app/icon.svg: the committed files must be the ones its manifest records.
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

describe("the brand assets", () => {
  it("record the script and the mark they were drawn from", () => {
    expect(Object.keys(manifest.inputs)).toEqual([
      "scripts/generate-brand-assets.mjs",
      "src/app/icon.svg",
    ]);
    expect(Object.keys(manifest.outputs).sort()).toEqual([
      "src/app/apple-icon.png",
      "src/app/favicon.ico",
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

  it("the apple-touch icon is a 180 px PNG", () => {
    const png = read("src/app/apple-icon.png");
    expect(png.subarray(1, 4).toString()).toBe("PNG");
    expect([png.readUInt32BE(16), png.readUInt32BE(20)]).toEqual([180, 180]);
  });
});
