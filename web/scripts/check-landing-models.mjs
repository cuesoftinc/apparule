// The landing's body models keep the shape body.ts reads: a node named "body" whose mesh has a
// primitive in the "skin" material, and the tee and shorts meshes. A model exported another way
// loads, then fails at start and every 3D scene shows "cannot draw", so the build stops here instead.
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";

const DIR = new URL("../public/landing/models/", import.meta.url).pathname;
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

const problems = [];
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

if (problems.length) {
  console.error(
    "Landing body models break body.ts:\n  " + problems.join("\n  "),
  );
  process.exit(1);
}
console.log(`landing models: ${BODY_MODELS.length} body models fit body.ts`);
