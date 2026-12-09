// The choices of the 3D body's look: api/segmentation's body3d builds these ids (docs/api.md, PUT /me/body/look).
export interface LookChoice {
  id: string;
  label: string;
}
export interface Swatch extends LookChoice {
  colour: string;
}

export const HAIR_STYLES: LookChoice[] = [
  { id: "afro", label: "Afro" },
  { id: "twists", label: "Twists" },
  { id: "locs", label: "Locs" },
  { id: "braids", label: "Braids" },
  { id: "low_cut", label: "Low Cut" },
  { id: "fade", label: "Fade" },
  { id: "bald", label: "Bald" },
  { id: "straight", label: "Straight" },
  { id: "wavy", label: "Wavy" },
  { id: "bob", label: "Bob" },
  { id: "side_part", label: "Side Part" },
  { id: "crop", label: "Crop" },
  { id: "hijab", label: "Hijab" },
  { id: "head_wrap", label: "Head Wrap" },
];

/** Cloth worn on the head: its colour is a fabric, not a hair colour. */
export const WRAPS = ["hijab", "head_wrap"];
export const isWrap = (hair: string) => WRAPS.includes(hair);

export const HAIR_COLOURS: Swatch[] = [
  { id: "black", label: "Black", colour: "#14100e" },
  { id: "dark_brown", label: "Dark Brown", colour: "#2e1e16" },
  { id: "brown", label: "Brown", colour: "#4e3422" },
  { id: "auburn", label: "Auburn", colour: "#68301c" },
  { id: "burgundy", label: "Burgundy", colour: "#4a1622" },
  { id: "blonde", label: "Blonde", colour: "#b08852" },
  { id: "grey", label: "Grey", colour: "#969492" },
  { id: "white", label: "White", colour: "#dedcd6" },
];

export const WRAP_COLOURS: Swatch[] = [
  { id: "ivory", label: "Ivory", colour: "#d6cec0" },
  { id: "black", label: "Black", colour: "#222123" },
  { id: "navy", label: "Navy", colour: "#263252" },
  { id: "sage", label: "Sage", colour: "#84947c" },
  { id: "terracotta", label: "Terracotta", colour: "#b0624c" },
  { id: "dusty_rose", label: "Dusty Rose", colour: "#c49290" },
];

/** Light to deep, the sRGB of each tone's skin albedo. */
export const SKIN_TONES: Swatch[] = [
  { id: "very_light", label: "Very Light", colour: "#ebc5b0" },
  { id: "light", label: "Light", colour: "#d2ab94" },
  { id: "light_medium", label: "Light Medium", colour: "#b99279" },
  { id: "medium", label: "Medium", colour: "#9c765c" },
  { id: "medium_deep", label: "Medium Deep", colour: "#825e44" },
  { id: "deep", label: "Deep", colour: "#68462e" },
  { id: "very_deep", label: "Very Deep", colour: "#51331d" },
  { id: "ebony", label: "Ebony", colour: "#3e2310" },
];
