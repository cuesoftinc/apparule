// Two checks on the landing's models.
//
// 1. The landing's body models keep the shape body.ts reads: a node named "body" whose mesh has a
// primitive in the "skin" material, and the tee and shorts meshes. A model exported another way
// loads, then fails at start and every 3D scene shows "cannot draw", so the build stops here instead.
//
// 2. No retired model picture is left anywhere in mobile/ or web/. When the landing moved to the one
// current model (F1 and M1, R154) the app kept the old body on its onboarding page, so every
// earlier version of a model picture is listed in retired-model-images.json by SHA-256, and the
// ones that look unlike every current picture also by a 256-bit difference hash, which catches a
// re-encode, a resize or a crop-free copy under another name. Any tracked or new file in mobile/
// or web/ that matches fails the build.
//
// Retire a picture when it is replaced (a git object or a file):
//   node scripts/check-landing-models.mjs --retire HEAD~1:mobile/flutter/assets/onboarding/body.jpg
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { readdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import sharp from "sharp"; // next's bundled optional dependency

const DIR = new URL("../public/landing/models/", import.meta.url).pathname;
const ROOT = new URL("../../", import.meta.url).pathname;
const RETIRED = new URL("./retired-model-images.json", import.meta.url)
  .pathname;
const PICTURE = /\.(png|jpe?g|webp|avif|gif)$/i;
const BINARY = /\.(png|jpe?g|webp|avif|gif|glb|mp4|webm)$/i;
// a re-encode or a resize of the same picture lands within a few bits; a new picture of the
// same pose (the same scene re-rendered from the new model) lands well over 20
const SAME_PICTURE_BITS = 12;
// only the bare model renders and photographs are matched by look; app screens, clip posters
// and scene posters are re-recorded often and keep most of their layout, so they match by bytes
const BY_LOOK =
  /(body-render-|sample_|models\/photo-|capture-(front|side)-(light|dark)\.w|try-on-render|onboarding\/body\.)/;
// a retired picture keeps its difference hash only when every current picture is this far away
const DISTINCT_BITS = 24;

const problems = [];

// 1. body models
// the garment models are read by garment.ts, which takes the first mesh it finds
const BODY_MODELS = readdirSync(DIR).filter(
  (f) => f.endsWith(".glb") && !f.startsWith("garment"),
);

function gltfJson(file) {
  const bytes = readFileSync(file);
  if (bytes.readUInt32LE(0) !== 0x46546c67) throw new Error("not a GLB");
  const length = bytes.readUInt32LE(12);
  return JSON.parse(bytes.subarray(20, 20 + length).toString("utf8"));
}

for (const name of BODY_MODELS) {
  const gltf = gltfJson(join(DIR, name));
  const meshOf = (nodeName) => {
    const node = (gltf.nodes ?? []).find((n) => n.name === nodeName);
    return node && node.mesh !== undefined ? gltf.meshes[node.mesh] : null;
  };
  const body = meshOf("body");
  if (!body) {
    problems.push(`${name}: no node named "body" with a mesh`);
  } else {
    const materials = body.primitives.map(
      (p) => gltf.materials?.[p.material]?.name,
    );
    if (!materials.includes("skin"))
      problems.push(
        `${name}: the "body" mesh has no primitive in the "skin" material (has ${materials.join(", ")})`,
      );
  }
  for (const cloth of ["tee", "shorts"])
    if (!meshOf(cloth)) problems.push(`${name}: no node named "${cloth}"`);
}

// 2. retired model pictures
const sha256 = (bytes) => createHash("sha256").update(bytes).digest("hex");

/** 16 by 16 difference hash of the picture's brightness, as 64 hex digits. */
async function dhash(bytes) {
  const { data } = await sharp(bytes)
    .greyscale()
    .resize(17, 16, { fit: "fill", kernel: "lanczos3" })
    .raw()
    .toBuffer({ resolveWithObject: true });
  let bits = 0n;
  for (let y = 0; y < 16; y++)
    for (let x = 0; x < 16; x++)
      bits = (bits << 1n) | (data[y * 17 + x] > data[y * 17 + x + 1] ? 1n : 0n);
  return bits.toString(16).padStart(64, "0");
}

function distance(a, b) {
  let x = BigInt(`0x${a}`) ^ BigInt(`0x${b}`);
  let n = 0;
  for (; x; x &= x - 1n) n++;
  return n;
}

/** Every tracked or new (not ignored) picture, model and clip under mobile/ and web/. */
function currentFiles() {
  const out = execFileSync(
    "git",
    ["ls-files", "-co", "--exclude-standard", "--", "mobile", "web"],
    { cwd: ROOT, encoding: "utf8", maxBuffer: 64 << 20 },
  );
  return out.split("\n").filter((f) => BINARY.test(f));
}

async function currentHashes(files) {
  const result = [];
  for (const file of files) {
    let bytes;
    try {
      bytes = readFileSync(join(ROOT, file));
    } catch {
      continue; // deleted in the working tree
    }
    let dh = null;
    if (PICTURE.test(file))
      dh = await dhash(bytes).catch((e) => {
        problems.push(`${file} could not be read as a picture: ${e.message}`);
        return null;
      });
    result.push({ file, sha256: sha256(bytes), dhash: dh });
  }
  return result;
}

const manifest = JSON.parse(readFileSync(RETIRED, "utf8"));
const files = currentFiles();

const retireAt = process.argv.indexOf("--retire");
if (retireAt !== -1) {
  const current = await currentHashes(files);
  const currentShas = new Set(current.map((c) => c.sha256));
  const known = new Set(manifest.retired.map((r) => r.sha256));
  for (const spec of process.argv.slice(retireAt + 1)) {
    const bytes = spec.includes(":")
      ? execFileSync("git", ["cat-file", "blob", spec], {
          cwd: ROOT,
          maxBuffer: 256 << 20,
        })
      : readFileSync(spec);
    const was = spec.includes(":") ? spec.slice(spec.indexOf(":") + 1) : spec;
    const entry = { was, sha256: sha256(bytes) };
    if (known.has(entry.sha256)) continue;
    if (currentShas.has(entry.sha256)) {
      console.error(`skipped ${spec}: still in use, byte for byte`);
      continue;
    }
    if (PICTURE.test(was) && BY_LOOK.test(was)) {
      const dh = await dhash(bytes);
      const nearest = Math.min(
        256,
        ...current.filter((c) => c.dhash).map((c) => distance(c.dhash, dh)),
      );
      if (nearest > DISTINCT_BITS) entry.dhash = dh;
    }
    manifest.retired.push(entry);
    known.add(entry.sha256);
  }
  manifest.retired.sort((a, b) =>
    a.was === b.was
      ? a.sha256.localeCompare(b.sha256)
      : a.was.localeCompare(b.was),
  );
  writeFileSync(RETIRED, JSON.stringify(manifest, null, 2) + "\n");
  console.log(`retired model pictures: ${manifest.retired.length} listed`);
  process.exit(0);
}

const bySha = new Map(manifest.retired.map((r) => [r.sha256, r]));
const looks = manifest.retired.filter((r) => r.dhash);
for (const c of await currentHashes(files)) {
  const exact = bySha.get(c.sha256);
  if (exact) {
    problems.push(`${c.file} is the retired ${exact.was}, byte for byte`);
    continue;
  }
  if (!c.dhash) continue;
  for (const r of looks) {
    const bits = distance(c.dhash, r.dhash);
    if (bits <= SAME_PICTURE_BITS) {
      problems.push(
        `${c.file} looks like the retired ${r.was} (${bits} of 256 bits apart)`,
      );
      break;
    }
  }
}

if (problems.length) {
  console.error(
    "Landing models check failed (replace a retired picture with the current model's, " +
      "from public/landing/models/ or public/demo/):\n  " +
      problems.join("\n  "),
  );
  process.exit(1);
}
console.log(
  `landing models: ${BODY_MODELS.length} body models fit body.ts; ` +
    `${files.length} files in mobile and web free of ${manifest.retired.length} retired model pictures`,
);
