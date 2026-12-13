import { N_ } from "@/i18n/marker";
// The choices of the 3D body's look: api/segmentation's body3d builds these ids (docs/api.md, PUT /me/body/look).
export interface LookChoice {
  id: string;
  label: string;
}
export interface Swatch extends LookChoice {
  colour: string;
}

export const HAIR_STYLES: LookChoice[] = [
  { id: "afro", label: N_("Afro") },
  { id: "twists", label: N_("Twists") },
  { id: "locs", label: N_("Locs") },
  { id: "braids", label: N_("Braids") },
  { id: "low_cut", label: N_("Low Cut") },
  { id: "fade", label: N_("Fade") },
  { id: "bald", label: N_("Bald") },
  { id: "straight", label: N_("Straight") },
  { id: "wavy", label: N_("Wavy") },
  { id: "bob", label: N_("Bob") },
  { id: "side_part", label: N_("Side Part") },
  { id: "crop", label: N_("Crop") },
  { id: "hijab", label: N_("Hijab") },
  { id: "head_wrap", label: N_("Head Wrap") },
];

/** Cloth worn on the head: its colour is a fabric, not a hair colour. */
export const WRAPS = ["hijab", "head_wrap"];
export const isWrap = (hair: string) => WRAPS.includes(hair);

export const HAIR_COLOURS: Swatch[] = [
  { id: "black", label: N_("Black"), colour: "#14100e" },
  { id: "dark_brown", label: N_("Dark Brown"), colour: "#2e1e16" },
  { id: "brown", label: N_("Brown"), colour: "#4e3422" },
  { id: "auburn", label: N_("Auburn"), colour: "#68301c" },
  { id: "burgundy", label: N_("Burgundy"), colour: "#4a1622" },
  { id: "blonde", label: N_("Blonde"), colour: "#b08852" },
  { id: "grey", label: N_("Grey"), colour: "#969492" },
  { id: "white", label: N_("White"), colour: "#dedcd6" },
];

export const WRAP_COLOURS: Swatch[] = [
  { id: "ivory", label: N_("Ivory"), colour: "#d6cec0" },
  { id: "black", label: N_("Black"), colour: "#222123" },
  { id: "navy", label: N_("Navy"), colour: "#263252" },
  { id: "sage", label: N_("Sage"), colour: "#84947c" },
  { id: "terracotta", label: N_("Terracotta"), colour: "#b0624c" },
  { id: "dusty_rose", label: N_("Dusty Rose"), colour: "#c49290" },
];

/** Light to deep, the sRGB of each tone's skin albedo. */
export const SKIN_TONES: Swatch[] = [
  { id: "very_light", label: N_("Very Light"), colour: "#ebc5b0" },
  { id: "light", label: N_("Light"), colour: "#d2ab94" },
  { id: "light_medium", label: N_("Light Medium"), colour: "#b99279" },
  { id: "medium", label: N_("Medium"), colour: "#9c765c" },
  { id: "medium_deep", label: N_("Medium Deep"), colour: "#825e44" },
  { id: "deep", label: N_("Deep"), colour: "#68462e" },
  { id: "very_deep", label: N_("Very Deep"), colour: "#51331d" },
  { id: "ebony", label: N_("Ebony"), colour: "#3e2310" },
];
