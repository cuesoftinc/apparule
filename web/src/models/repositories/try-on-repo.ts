// Try On repository: GET /posts/{id}/try-on, the fit, the saved choice and
// the designer's garment sketches (TEST_MODE answers from the mock server).
import { apiFetch, type Page } from "@/lib/api";
import type {
  FitAnswer,
  GarmentSketch,
  PersonKind,
  PhotoConsent,
  RenderAnswer,
  SketchInput,
  TryOnConsent,
  TryOnLook,
  TryOnRender,
} from "../entities/try-on";

const isPersonKind = (v: unknown): v is PersonKind =>
  v === "photo" || v === "body";

/** One tolerant read of a picture: a ready one without a url reads as none. */
export function parseRender(raw: unknown): TryOnRender | null {
  if (!raw || typeof raw !== "object") return null;
  const r = raw as Partial<TryOnRender>;
  const url =
    typeof r.image_url === "string" && r.image_url ? r.image_url : null;
  if (r.status === "ready") {
    return url
      ? {
          status: "ready",
          image_url: url,
          person_kind: isPersonKind(r.person_kind) ? r.person_kind : null,
        }
      : null;
  }
  if (r.status === "failed") {
    return {
      status: "failed",
      image_url: null,
      person_kind: null,
      reason: typeof r.reason === "string" ? r.reason : null,
    };
  }
  return r.status === "rendering"
    ? { status: "rendering", image_url: null, person_kind: null }
    : null;
}

/** One tolerant read of the render call: anything but a ready picture is still rendering. */
export function parseRenderAnswer(raw: unknown): RenderAnswer {
  const render = parseRender(raw);
  return render?.status === "ready" && render.image_url
    ? {
        status: "ready",
        image_url: render.image_url,
        person_kind: render.person_kind ?? "body",
      }
    : { status: "rendering" };
}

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
    render: parseRender(raw.render),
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

  /**
   * POST /api/v1/posts/{id}/try-on/render — the photo-realistic picture (R59):
   * 200 ready, 202 rendering (ask again); 409 no_person and consent_required,
   * 429, 404 and 503 capability_unavailable arrive as ApiError.
   */
  render: async (
    postId: string,
    choice: { fabric_id: string | null; colour_id: string | null },
    signal?: AbortSignal,
  ): Promise<RenderAnswer> =>
    parseRenderAnswer(
      await apiFetch<unknown>(`/v1/posts/${postId}/try-on/render`, {
        method: "POST",
        json: {
          ...(choice.fabric_id ? { fabric_id: choice.fabric_id } : {}),
          ...(choice.colour_id ? { colour_id: choice.colour_id } : {}),
        },
        signal,
      }),
    ),

  /** DELETE /api/v1/posts/{id}/try-on/render — removes the caller's pictures of the look. */
  deleteRender: (postId: string) =>
    apiFetch<void>(`/v1/posts/${postId}/try-on/render`, { method: "DELETE" }),

  /** GET /api/v1/me/try-on-consent — the stored answer; false with no `updated_at` was never asked. */
  consent: async (): Promise<PhotoConsent> => {
    const body = await apiFetch<
      (Partial<TryOnConsent> & { updated_at?: string | null }) | undefined
    >("/v1/me/try-on-consent");
    if (body?.try_on_photo_consent === true) return "allowed";
    return body?.updated_at ? "declined" : "unasked";
  },

  /** PUT /api/v1/me/try-on-consent — allow or refuse sending the caller's photo to the provider. */
  setConsent: async (allowed: boolean): Promise<TryOnConsent> => {
    const body = await apiFetch<Partial<TryOnConsent> | undefined>(
      "/v1/me/try-on-consent",
      { method: "PUT", json: { try_on_photo_consent: allowed } },
    );
    return { try_on_photo_consent: body?.try_on_photo_consent === true };
  },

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
