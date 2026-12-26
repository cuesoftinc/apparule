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
  designer: {
    id?: string;
    username: string;
    display_name: string;
    avatar_url?: string | null;
    verified?: boolean;
  };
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
  /** The shopper's previous picture of this look (R59); null before the first. */
  render: TryOnRender | null;
  /** Whether the designer takes requests on the look (Request this is offered). */
  takes_requests?: boolean;
}

/** Who the picture shows: the shopper's own photo, or a render of their 3D body. */
export type PersonKind = "photo" | "body";

/** A picture of the shopper wearing the look; the url is signed and private. */
export interface TryOnRender {
  status: "ready" | "rendering" | "failed";
  image_url: string | null;
  person_kind: PersonKind | null;
  /** Why a failed picture failed, when the server says (a code such as `render_provider_out_of_credits`). */
  reason?: string | null;
}

/** POST /posts/{id}/try-on/render: 200 ready, 202 still rendering. */
export type RenderAnswer =
  | { status: "ready"; image_url: string; person_kind: PersonKind }
  | { status: "rendering" };

/** GET and PUT /me/try-on-consent. */
export interface TryOnConsent {
  try_on_photo_consent: boolean;
}

/**
 * The stored answer to the photo consent: allowed, declined (Not Now, which
 * the server keeps), or never asked (false with no `updated_at`).
 */
export type PhotoConsent = "allowed" | "declined" | "unasked";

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
