// The link cards are rendered by the Cuesoft design system (web/tools/og-card), never drawn by hand: the committed image must be the one its manifest records.
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it } from "vitest";

const read = (path: string) => readFileSync(resolve(path));
const manifestOf = (name: string) =>
  JSON.parse(read(`tools/og-card/${name}.manifest.json`).toString()) as {
    package: string;
    version: string;
    image: string;
    generator: string;
    html: string;
  };
const pin = (
  JSON.parse(read("tools/og-card/package.json").toString()) as {
    dependencies: Record<string, string>;
  }
).dependencies["@cuesoftinc/design-system"];

describe.each([
  ["commercial", "public/og-image.png"],
  ["open-source", "public/og-image-open-source.png"],
])("the %s link card", (name, image) => {
  it("is the image its manifest records, 1200 by 628", () => {
    const png = read(image);
    expect(createHash("sha256").update(png).digest("hex")).toBe(
      manifestOf(name).image,
    );
    expect(png.readUInt32BE(16)).toBe(1200);
    expect(png.readUInt32BE(20)).toBe(628);
  });

  it("was rendered by the design system version the tool pins", () => {
    const manifest = manifestOf(name);
    expect(manifest.package).toBe("@cuesoftinc/design-system");
    expect(manifest.version).toBe(pin);
    expect(pin).toMatch(/^\d+\.\d+\.\d+$/);
    expect(manifest.generator).toMatch(/^[0-9a-f]{64}$/);
    expect(manifest.html).toMatch(/^[0-9a-f]{64}$/);
  });
});

describe("the two cards", () => {
  it("differ, since the editions publish different copy", () => {
    expect(manifestOf("commercial").image).not.toBe(
      manifestOf("open-source").image,
    );
  });
});
