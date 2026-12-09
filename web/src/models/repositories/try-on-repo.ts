// Try On repository: GET /posts/{id}/try-on, the fit, the saved choice and
// the designer's garment sketches (TEST_MODE answers from the mock server).
import { apiFetch, type Page } from "@/lib/api";
import type {
  FitAnswer,
  GarmentSketch,
  SketchInput,
  TryOnLook,
} from "../entities/try-on";

/** One tolerant read of a look: lists default to empty, garment_3d to null. */
export function parseLook(
  raw: Partial<TryOnLook> & { post_id: string },
): TryOnLook {
  const garment = raw.garment_3d;
  return {
    post_id: raw.post_id,
    title: raw.title ?? "",
    designer: raw.designer ?? { username: "", display_name: "" },
    city: raw.city ?? "",
    fabrics: Array.isArray(raw.fabrics) ? raw.fabrics : [],
    colours: Array.isArray(raw.colours) ? raw.colours : [],
    size_label: raw.size_label ?? "",
    size_note: raw.size_note ?? "",
    lead_days: raw.lead_days ?? 0,
    price: raw.price ?? null,
    render_url: raw.render_url ?? null,
    choice: raw.choice ?? null,
    garment_3d: garment
      ? {
          status: garment.status,
          kind: garment.kind ?? "post",
          glb_url: garment.glb_url ?? null,
          preview_url: garment.preview_url ?? null,
          wearer: garment.wearer ?? null,
          base_colour: garment.base_colour || "#cccccc",
        }
      : null,
  };
}

export const tryOnRepo = {
  /** GET /api/v1/posts/{id}/try-on */
  look: async (postId: string): Promise<TryOnLook> =>
    parseLook(
      await apiFetch<Partial<TryOnLook> & { post_id: string }>(
        `/v1/posts/${postId}/try-on`,
      ),
    ),

  /**
   * POST /api/v1/posts/{id}/try-on/fit — 200 the glb with the shopper's body
   * and the garment fitted to it, 202 still fitting; 409 no_measurements and
   * 404 (no ready garment) arrive as ApiError.
   */
  fit: (postId: string) =>
    apiFetch<FitAnswer>(`/v1/posts/${postId}/try-on/fit`, { method: "POST" }),

  /** PUT /api/v1/posts/{id}/try-on/choice */
  saveChoice: (
    postId: string,
    choice: { fabric_id: string | null; colour_id: string | null },
  ) =>
    apiFetch<unknown>(`/v1/posts/${postId}/try-on/choice`, {
      method: "PUT",
      json: choice,
    }),

  /** POST /api/v1/designer/garment-sketches */
  createSketch: (input: SketchInput) =>
    apiFetch<GarmentSketch>("/v1/designer/garment-sketches", {
      method: "POST",
      json: input,
    }),

  /** GET /api/v1/designer/garment-sketches */
  sketches: () =>
    apiFetch<Page<GarmentSketch>>("/v1/designer/garment-sketches"),

  /** POST /api/v1/posts/{id}/garment-3d — attaches a ready sketch garment. */
  attachSketch: (postId: string, sketchId: string) =>
    apiFetch<unknown>(`/v1/posts/${postId}/garment-3d`, {
      method: "POST",
      json: { sketch_id: sketchId },
    }),
};
