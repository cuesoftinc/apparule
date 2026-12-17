// The caller's 3D body — GET /api/v1/me/body (api.md §2).
import type { MeasurementTemplate } from "./measurement";

/** The template the body is built for; neutral when the customer has set none. */
export type BodySex = MeasurementTemplate | "neutral";

/** What the body wears: hair is a style id, hair_colour a hair colour (a fabric for a hijab or head wrap), skin_tone one of eight tones. */
export interface BodyLook {
  hair: string;
  hair_colour: string;
  skin_tone: string;
  /** False until the customer picks a tone; the picker asks once. */
  skin_tone_chosen: boolean;
  /** Where the tone comes from: the customer's pick, their front photo (the default until they pick), or the plain default. */
  skin_tone_source?: "chosen" | "photo" | "default";
}

/** PUT /api/v1/me/body/look — any of the three. */
export interface BodyLookInput {
  hair?: string;
  hair_colour?: string;
  skin_tone?: string;
}

export type BodyModel =
  | {
      status: "ready";
      model_url: string;
      key: string;
      session_id: string;
      measured_at: string;
      sex: BodySex;
      look: BodyLook;
    }
  | {
      /** The glb is being fitted: ask again after a short, growing pause. */
      status: "building";
      key: string;
      session_id: string;
      measured_at: string;
      sex: BodySex;
      look: BodyLook;
    }
  | {
      /** The build failed; asking again after about 30 seconds starts a new one. */
      status: "failed";
      reason: string;
      key: string;
      session_id: string;
      measured_at: string;
      sex: BodySex;
      look: BodyLook;
    }
  | { status: "no_measurements"; sex: BodySex; look: BodyLook };
