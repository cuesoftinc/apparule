// The garment's material in a loaded glb: the mesh material named "garment"
// is retinted and re-surfaced live, without reloading the model.
import {
  Color,
  MeshPhysicalMaterial,
  type Material,
  type Object3D,
} from "three";

export const GARMENT_MATERIAL = "garment";

export interface GarmentLook {
  /** '#rrggbb'; null keeps the colour the glb carries. */
  colour: string | null;
  /** Each surface number is null to keep the glb's own ("As Pictured"). */
  roughness: number | null;
  sheen: number | null;
  sheenRoughness: number | null;
  /** Scales the glb's own normal map; 0 to 2. */
  normalScale: number | null;
}

interface Remembered {
  colour: Color;
  roughness: number;
  sheen: number;
  sheenRoughness: number;
  normalScale: number;
}

const REMEMBER = "apparuleOriginal";

function materialsOf(root: Object3D): MeshPhysicalMaterial[] {
  const found = new Set<MeshPhysicalMaterial>();
  root.traverse((node) => {
    const mesh = node as { isMesh?: boolean; material?: Material | Material[] };
    if (!mesh.isMesh || !mesh.material) return;
    for (const m of Array.isArray(mesh.material)
      ? mesh.material
      : [mesh.material]) {
      if (m.name === GARMENT_MATERIAL && (m as MeshPhysicalMaterial).color) {
        found.add(m as MeshPhysicalMaterial);
      }
    }
  });
  return [...found];
}

/** Applies the look to every "garment" material under root; returns how many it changed. */
export function applyGarmentLook(root: Object3D, look: GarmentLook): number {
  const materials = materialsOf(root);
  for (const m of materials) {
    const bag = m.userData as Record<string, unknown>;
    if (!bag[REMEMBER]) {
      bag[REMEMBER] = {
        colour: m.color.clone(),
        roughness: m.roughness,
        sheen: m.sheen ?? 0,
        sheenRoughness: m.sheenRoughness ?? 1,
        normalScale: m.normalScale?.x ?? 1,
      } satisfies Remembered;
    }
    const original = bag[REMEMBER] as Remembered;
    m.color.copy(look.colour ? new Color(look.colour) : original.colour);
    m.roughness = look.roughness ?? original.roughness;
    m.sheen = look.sheen ?? original.sheen;
    m.sheenRoughness = look.sheenRoughness ?? original.sheenRoughness;
    const normal = look.normalScale ?? original.normalScale;
    m.normalScale?.set(normal, normal);
    m.needsUpdate = true;
  }
  return materials.length;
}
