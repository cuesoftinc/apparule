// One body everywhere (owner, 13 Dec 2026): every 3D body in the app and the landing, and every picture of one, comes
// from the app's own model files (mobile/flutter/assets/seed/dev/demo/body-sample*.glb). Fails when
//   - the landing's 3D models are not those same files;
//   - a picture of a body is not in the manifest (web/scripts/body-renders.json);
//   - a picture changed since it was recorded (replaced by hand), or its model changed since it was rendered.
// After re-rendering (scripts/landing-render.mjs, scripts/landing-capture-frames.mjs, mobile/flutter/tool/landing_screens.sh)
// record the new pictures with `node scripts/check-body-renders.mjs --write`. Run from web/.
import { createHash } from "node:crypto";
import { readFileSync, writeFileSync, existsSync } from "node:fs";
import { execFileSync } from "node:child_process";
import path from "node:path";

const ROOT = path.resolve(process.cwd(), "..");
const MANIFEST = path.join(process.cwd(), "scripts/body-renders.json");
const DEMO = "mobile/flutter/assets/seed/dev/demo";
const MODELS = {
  women: `${DEMO}/body-sample.glb`,
  men: `${DEMO}/body-sample-men.glb`,
  neutral: `${DEMO}/body-sample-neutral.glb`,
};
/** The landing's 3D bodies are the app's files, byte for byte. */
const SAME = {
  "web/public/landing/models/chosen.glb": MODELS.women,
  "web/public/landing/models/chosen-man.glb": MODELS.men,
};
/** Every picture of a body, by file name; each must be in the manifest. */
const PICTURE = [
  /(^|\/)body-render-[a-z-]+\.jpg$/,
  /(^|\/)sample_(frontal|side)(_men|_neutral)?\.png$/,
  /^web\/public\/landing\/models\/photo-[a-z-]+\.jpg$/,
  /(^|\/)try-on-render\.jpg$/,
  /^web\/public\/landing\/capture-(front|side)-(light|dark)\.w632\.webp$/,
  /^web\/public\/landing\/phone-(capture|body|try-on)-(light|dark)\.w(411|822)\.webp$/,
  /^web\/public\/landing\/scenes\/(body|garment)-start-[a-z-]+\.avif$/,
];
/** Which model a picture shows: the men's and neutral pictures by name, the rest the women's (the landing's chosen body). */
function modelOf(file) {
  if (/(-|_)men\b|photo-man-/.test(file)) return "men";
  if (/(-|_)neutral\b/.test(file)) return "neutral";
  return "women";
}

const sha = (file) =>
  createHash("sha256")
    .update(readFileSync(path.join(ROOT, file)))
    .digest("hex");
const tracked = execFileSync("git", ["ls-files"], {
  cwd: ROOT,
  encoding: "utf8",
})
  .split("\n")
  .filter(
    (f) => PICTURE.some((re) => re.test(f)) && existsSync(path.join(ROOT, f)),
  );
const models = Object.fromEntries(
  Object.entries(MODELS).map(([k, f]) => [k, sha(f)]),
);

if (process.argv.includes("--write")) {
  const pictures = Object.fromEntries(
    tracked
      .sort()
      .map((f) => [
        f,
        { model: modelOf(f), modelSha: models[modelOf(f)], sha: sha(f) },
      ]),
  );
  writeFileSync(
    MANIFEST,
    `${JSON.stringify({ models: MODELS, pictures }, null, 2)}\n`,
  );
  console.log(`body renders: recorded ${tracked.length} pictures`);
  process.exit(0);
}

const problems = [];
for (const [landing, app] of Object.entries(SAME))
  if (sha(landing) !== sha(app))
    problems.push(
      `${landing} is not ${app}: the landing must load the app's own body`,
    );
const manifest = JSON.parse(readFileSync(MANIFEST, "utf8"));
for (const f of tracked) {
  const entry = manifest.pictures[f];
  if (!entry)
    problems.push(
      `${f} is a picture of a body that is not in scripts/body-renders.json`,
    );
  else if (entry.sha !== sha(f))
    problems.push(
      `${f} changed since it was rendered (re-render it from its model, then --write)`,
    );
  else if (entry.modelSha !== models[entry.model])
    problems.push(
      `${f} was rendered from an older ${entry.model} model: re-render it`,
    );
}
for (const f of Object.keys(manifest.pictures))
  if (!tracked.includes(f))
    problems.push(`${f} is in the manifest but not in the repository`);

if (problems.length) {
  console.error(
    `body renders: ${problems.length} problem(s)\n${problems.map((p) => `  ${p}`).join("\n")}`,
  );
  process.exit(1);
}
console.log(
  `body renders: ${tracked.length} pictures drawn from the current models`,
);
