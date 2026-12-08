// Writes ios/Runner/AppIcon.icon (Icon Composer bundle) from assets/brand/src/mark.svg, and assets/brand/icon-bundle.manifest.json with the input and output hashes (test/store/store_graphics_test.dart fails when they no longer match).
// Usage: node tool/build_icon_bundle.mjs (run from mobile/flutter)
import { createHash } from "node:crypto";
import { mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";

const out = "ios/Runner/AppIcon.icon";
const mark = readFileSync("assets/brand/src/mark.svg", "utf8");
const [ring, letter] = [...mark.matchAll(/<path d="([^"]+)"/g)].map(
  (m) => m[1],
);
if (!ring || !letter)
  throw new Error("mark.svg: ring and letter paths not found");

// Figma App Icon: mark scaled 1.125 about the centre of the 1024 tile.
const svg = (body) =>
  `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">${body}</svg>\n`;
const glyph = (d, fill) =>
  svg(
    `<path transform="translate(512 512) scale(1.125)" d="${d}" fill="${fill}"/>`,
  );
const tile = (fill) => svg(`<rect width="1024" height="1024" fill="${fill}"/>`);

const light = { bg: "#6D5BE8", mark: "#FFFFFF" };
const dark = { bg: "#A296F4", mark: "#141824" };
const srgb = (hex) =>
  "srgb:" +
  [1, 3, 5]
    .map((i) => (parseInt(hex.slice(i, i + 2), 16) / 255).toFixed(5))
    .join(",") +
  ",1.00000";

rmSync(out, { recursive: true, force: true });
mkdirSync(`${out}/Assets`, { recursive: true });
const assets = {
  "background.svg": tile(light.bg),
  "ring.svg": glyph(ring, light.mark),
  "letter.svg": glyph(letter, light.mark),
};
for (const [name, body] of Object.entries(assets))
  writeFileSync(`${out}/Assets/${name}`, body);

const layer = (name, file, colours) => ({
  name,
  "image-name": file,
  "fill-specializations": [
    { value: { solid: srgb(colours[0]) } },
    { appearance: "dark", value: { solid: srgb(colours[1]) } },
  ],
  glass: name !== "background",
});
const group = (layers, extra = {}) => ({ layers, ...extra });
const icon = {
  groups: [
    group(
      [
        layer("ring", "ring.svg", [light.mark, dark.mark]),
        layer("letter", "letter.svg", [light.mark, dark.mark]),
      ],
      {
        shadow: { kind: "neutral", opacity: 0.35 },
        translucency: { enabled: false, value: 0 },
      },
    ),
    group([layer("background", "background.svg", [light.bg, dark.bg])]),
  ],
  "supported-platforms": { squares: ["iOS"] },
};
// Arrays of strings on one line, as the repository's formatter writes them.
const json = JSON.stringify(icon, null, 2).replace(
  /\[\s*("[^"\n]*"(?:,\s*"[^"\n]*")*)\s*\]/g,
  (_, items) => `[${items.replace(/,\s*/g, ", ")}]`,
);
writeFileSync(`${out}/icon.json`, json + "\n");

const sha256 = (file) =>
  createHash("sha256").update(readFileSync(file)).digest("hex");
const inputs = ["tool/build_icon_bundle.mjs", "assets/brand/src/mark.svg"];
const outputs = [
  ...Object.keys(assets).map((name) => `${out}/Assets/${name}`),
  `${out}/icon.json`,
].sort();
writeFileSync(
  "assets/brand/icon-bundle.manifest.json",
  `${JSON.stringify(
    {
      inputs: Object.fromEntries(inputs.map((f) => [f, sha256(f)])),
      outputs: Object.fromEntries(outputs.map((f) => [f, sha256(f)])),
    },
    null,
    2,
  )}\n`,
);
