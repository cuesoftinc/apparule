// What Try On offers to switch: the designer's own fabrics and colours when
// the look has them, the app's presets when it has none (R11).
import type { GarmentLook } from "@/components/body-viewer/garmentLook";
import type { Garment3d, TryOnColour, TryOnFabric, TryOnLook } from "@/models";
import { N_ } from "@/i18n/marker";

export interface FabricOption {
  id: string;
  name: string;
  /** True when the designer listed it: only these are saved with PUT /try-on/choice. */
  fromLook: boolean;
  /** Null for "As Pictured": the glb's own material, read from the seller's photo and listing, is left as it is. */
  surface: Pick<
    GarmentLook,
    "roughness" | "sheen" | "sheenRoughness" | "normalScale"
  > | null;
}

export const AS_PICTURED_ID = "as-pictured";

/** The first fabric, selected by default: the real item, as the seller's photo and listing show it. */
export const AS_PICTURED: FabricOption = {
  id: AS_PICTURED_ID,
  name: N_("As Pictured", "tryOnFabricAsPictured"),
  fromLook: false,
  surface: null,
};

export interface ColourOption {
  id: string;
  name: string;
  /** '#rrggbb', or null for the garment's own colour. */
  hex: string | null;
  fromLook: boolean;
}

/** Roughness, sheen and normal-map strength per preset fabric. */
export const FABRIC_PRESETS: FabricOption[] = [
  {
    id: "plain-cotton",
    name: "Plain Cotton",
    fromLook: false,
    surface: {
      roughness: 0.85,
      sheen: 0.1,
      sheenRoughness: 0.8,
      normalScale: 0.6,
    },
  },
  {
    id: "satin",
    name: "Satin",
    fromLook: false,
    surface: {
      roughness: 0.28,
      sheen: 0.9,
      sheenRoughness: 0.3,
      normalScale: 0.1,
    },
  },
  {
    id: "velvet",
    name: "Velvet",
    fromLook: false,
    surface: {
      roughness: 0.95,
      sheen: 1,
      sheenRoughness: 0.5,
      normalScale: 0.8,
    },
  },
  {
    id: "lace",
    name: "Lace",
    fromLook: false,
    surface: {
      roughness: 0.7,
      sheen: 0.2,
      sheenRoughness: 0.7,
      normalScale: 1.6,
    },
  },
  {
    id: "linen",
    name: "Linen",
    fromLook: false,
    surface: {
      roughness: 0.9,
      sheen: 0.05,
      sheenRoughness: 0.9,
      normalScale: 1.2,
    },
  },
  {
    id: "matte-wax-print",
    name: "Matte Wax Print",
    fromLook: false,
    surface: {
      roughness: 0.78,
      sheen: 0.15,
      sheenRoughness: 0.7,
      normalScale: 0.9,
    },
  },
];

/** Eight soft colours after the garment's own. */
export const SOFT_PALETTE: { id: string; name: string; hex: string }[] = [
  { id: "blush", name: "Blush", hex: "#E8B4B8" },
  { id: "sage", name: "Sage", hex: "#A8BFA3" },
  { id: "sky", name: "Sky", hex: "#9DBBDD" },
  { id: "lilac", name: "Lilac", hex: "#C3B1E1" },
  { id: "butter", name: "Butter", hex: "#EFDFA0" },
  { id: "apricot", name: "Apricot", hex: "#F2C29B" },
  { id: "stone", name: "Stone", hex: "#CFC7BC" },
  { id: "ivory", name: "Ivory", hex: "#F3EEE2" },
];

const TONE_HEX: Record<TryOnColour["tone"], string> = {
  indigo: "#7480C2",
  rose: "#DB93A3",
  sage: "#A3BA9F",
  ivory: "#F0EAD9",
};

const PLAIN = FABRIC_PRESETS[0]!;

/** A designer's fabric draws like the preset of the same name, else plain cotton. */
function surfaceFor(fabric: TryOnFabric): FabricOption["surface"] {
  const key = fabric.name.trim().toLowerCase();
  const match = FABRIC_PRESETS.find(
    (p) => p.name.toLowerCase() === key || key.includes(p.name.toLowerCase()),
  );
  return (match ?? PLAIN).surface!;
}

export function fabricOptions(look: TryOnLook): FabricOption[] {
  if (look.fabrics.length === 0) return [AS_PICTURED, ...FABRIC_PRESETS];
  return [
    AS_PICTURED,
    ...look.fabrics.map((f) => ({
      id: f.id,
      name: f.name,
      fromLook: true,
      surface: surfaceFor(f),
    })),
  ];
}

export const ORIGINAL_COLOUR_ID = "original";

export function colourOptions(
  look: TryOnLook,
  garment: Pick<Garment3d, "base_colour">,
): ColourOption[] {
  const original: ColourOption = {
    id: ORIGINAL_COLOUR_ID,
    name: "Original",
    hex: garment.base_colour,
    fromLook: false,
  };
  if (look.colours.length === 0) {
    return [original, ...SOFT_PALETTE.map((c) => ({ ...c, fromLook: false }))];
  }
  return [
    original,
    ...look.colours.map((c) => ({
      id: c.id,
      name: c.name,
      hex: TONE_HEX[c.tone] ?? null,
      fromLook: true,
    })),
  ];
}

/** The material look for a picked fabric and colour. The garment's own colour keeps the glb's colour. */
export function garmentLookFor(
  fabric: FabricOption,
  colour: ColourOption,
): GarmentLook {
  return {
    colour: colour.id === ORIGINAL_COLOUR_ID ? null : colour.hex,
    roughness: fabric.surface?.roughness ?? null,
    sheen: fabric.surface?.sheen ?? null,
    sheenRoughness: fabric.surface?.sheenRoughness ?? null,
    normalScale: fabric.surface?.normalScale ?? null,
  };
}
