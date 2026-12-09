// Try On entities: docs/api.md §2.12 (the look) plus the 3D garment, the
// fit answer and the designer's garment sketches.

export type Garment3dStatus = "queued" | "processing" | "ready" | "failed";

/** The post's 3D garment; null on the look until a conversion exists. */
export interface Garment3d {
  status: Garment3dStatus;
  kind: "post" | "sketch";
  glb_url: string | null;
  preview_url: string | null;
  wearer: string | null;
  /** '#rrggbb', the garment's own colour. */
  base_colour: string;
}

export interface TryOnFabric {
  id: string;
  name: string;
}

export interface TryOnColour {
  id: string;
  name: string;
  tone: "indigo" | "rose" | "sage" | "ivory";
}

export interface TryOnLook {
  post_id: string;
  title: string;
  designer: { username: string; display_name: string };
  city: string;
  fabrics: TryOnFabric[];
  colours: TryOnColour[];
  size_label: string;
  size_note: string;
  lead_days: number;
  price: { amount_minor: number; currency: string } | null;
  render_url: string | null;
  choice: { fabric_id: string | null; colour_id: string | null } | null;
  garment_3d: Garment3d | null;
}

/** POST /posts/{id}/try-on/fit: 200 ready, 202 still fitting. */
export type FitAnswer =
  | { status: "ready"; glb_url: string; body_included: true }
  | { status: "processing" };

/** What the shopper picked, carried into the order request (R14). */
export interface OrderChoice {
  fabric: { id: string | null; name: string } | null;
  colour: { id: string | null; name: string; hex: string } | null;
}

export type SketchStatus = "queued" | "processing" | "ready" | "failed";

export interface GarmentSketch {
  id: string;
  title: string;
  status: SketchStatus;
  preview_url: string | null;
  glb_url: string | null;
  base_colour: string | null;
}

export interface SketchInput {
  image_key: string;
  title: string;
  wearer_hint?: string;
}
