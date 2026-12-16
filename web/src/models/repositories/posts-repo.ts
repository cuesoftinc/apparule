// Posts + engagement + social graph repository — api.md §5.
// Likes/saves/follows are idempotent PUT-style toggles with optimistic-client
// semantics (MI-18) — controllers flip UI state first, then call these.
import { env } from "@/config/env";
import { ApiError, apiFetch, type Page } from "@/lib/api";
import type { PostAudience, TagVocabulary } from "@/lib/post-tags";
import type { Comment, Post } from "../entities/post";
import { asPost, type PostOrReel } from "./post-or-reel";
import {
  pollUntil,
  throughColdStart,
  uploadWithTicket,
  type UploadTicket,
} from "./upload";

interface MediaBatch {
  id: string;
  status: "awaiting_upload" | "ready" | "in_review" | "refused";
  items: { id: string; url: string; width: number; height: number }[];
  upload?: UploadTicket;
}

/** POST /v1/media/appeals: the photo now waits for staff. */
export interface AppealResult {
  batch_id: string;
  status: "in_review";
  message: string;
}

/** The upload gate's refusal codes (docs/flows/upload-gate.md); a 422. */
export const GATE_REFUSALS = [
  "refused_not_fashion",
  "refused_unsure",
  "refused_unsafe",
] as const;

/** What an upload is for: a post's photos, a story, a Reel's video, a garment sketch, an event cover or a profile photo. */
export type MediaKind =
  "post" | "story" | "reel" | "sketch" | "event_cover" | "avatar";

export interface PostCreate {
  caption: string;
  style_tags: string[];
  base_price_cents: number | null;
  /** The price with its currency: the API never assumes one for a bare amount. */
  price: { amount_minor: number; currency: string } | null;
  turnaround_days: number;
  /** Optional garment length in cm (20 to 300), given to the 3D garment reader. */
  garment_length_cm?: number;
  /** `media_id` names an uploaded image on the real backend (§6.1). */
  media: { url: string; alt_text: string; media_id?: string }[];
}

/** POST /v1/posts/tag-suggestions: the suggested audience and tags for a post's pictures (R120). */
export interface TagSuggestion {
  /** Null when the server could not tell. */
  audience: PostAudience | null;
  tags: string[];
  vocabulary: TagVocabulary;
}

export const postsRepo = {
  /** POST /v1/posts/{id}/repost — idempotent (C43). */
  repost: (id: string) =>
    apiFetch<{ reposted: boolean; repost_count: number }>(
      `/v1/posts/${id}/repost`,
      { method: "POST" },
    ),
  unrepost: (id: string) =>
    apiFetch<{ reposted: boolean; repost_count: number }>(
      `/v1/posts/${id}/repost`,
      { method: "DELETE" },
    ),

  /** POST /v1/posts/{id}/share — counts one share per account (the link copied or sent). */
  share: (id: string) =>
    apiFetch<{ share_count: number }>(`/v1/posts/${id}/share`, {
      method: "POST",
    }),

  /** GET /api/v1/posts/{id} — public permalink /p/{id}; a Reel answers as a video Post. */
  get: async (id: string): Promise<Post> =>
    asPost(await apiFetch<PostOrReel>(`/v1/posts/${id}`)),

  /**
   * Composer image upload. TEST_MODE: POST /media (the mock's object-storage
   * stand-in). Real backend: reserve a media batch (ticket) → upload to
   * api/uploads → poll until stored; `url` is a short-lived preview.
   */
  uploadMedia: async (
    image: File,
    options: {
      kind?: MediaKind;
      durationMs?: number;
      /** The share of the file sent, 0 to 1. */
      onProgress?: (fraction: number) => void;
      /** The file is up and the gate is judging it. */
      onChecking?: () => void;
      /** The safety check is starting after a quiet spell; the file goes again. */
      onSafetyCheckStarting?: () => void;
    } = {},
  ): Promise<{ id: string; url: string }> => {
    const kind = options.kind ?? "post";
    if (!env.testMode) {
      const batch = await apiFetch<MediaBatch>("/v1/media/tickets", {
        method: "POST",
        json: { kind, count: 1 },
      });
      const upload = batch.upload!;
      await throughColdStart(
        (sent) =>
          uploadWithTicket(upload, [["images", image]], (fraction) => {
            sent();
            options.onProgress?.(fraction);
          }),
        options.onSafetyCheckStarting,
      );
      options.onChecking?.();
      const ready = await pollUntil(
        () => apiFetch<MediaBatch>(`/v1/media/batches/${batch.id}`),
        (b) => b.status === "ready",
        { intervalMs: 1000, timeoutMs: 60_000 },
      );
      const item = ready.items[0];
      if (!item)
        throw new ApiError("upload_failed", "The image didn't upload", 503);
      return { id: item.id, url: item.url };
    }
    const form = new FormData();
    form.set("image", image);
    form.set("kind", kind);
    if (options.durationMs) form.set("duration_ms", String(options.durationMs));
    const uploaded = await throughColdStart(
      (sent) =>
        apiFetch<{ id: string; url: string }>("/v1/media", {
          method: "POST",
          body: form,
          onUploadProgress: (fraction) => {
            sent();
            options.onProgress?.(fraction);
          },
        }),
      options.onSafetyCheckStarting,
    );
    options.onChecking?.();
    return uploaded;
  },

  /**
   * Ask staff to look at a photo the gate was unsure about. `token` is the
   * `details.appeal_token` of the refused_unsure error.
   */
  askForReview: (token: string) =>
    apiFetch<AppealResult>("/v1/media/appeals", {
      method: "POST",
      json: { appeal_token: token },
    }),

  /** POST /api/v1/posts (designer, KYC-gated). */
  create: (input: PostCreate) =>
    apiFetch<Post>("/v1/posts", { method: "POST", json: input }),

  /**
   * POST /api/v1/posts/tag-suggestions: the audience and tags the server reads
   * from [mediaIds] (1 to 4 pictures already uploaded for the post) and the
   * [caption]. It answers audience null and no tags, never an error, when the
   * model is off.
   */
  tagSuggestions: (mediaIds: string[], caption: string, signal?: AbortSignal) =>
    apiFetch<TagSuggestion>("/v1/posts/tag-suggestions", {
      method: "POST",
      signal,
      json: {
        media: mediaIds.map((media_id) => ({ media_id })),
        caption: caption.trim() || undefined,
      },
    }),

  /** PATCH /api/v1/posts/{id}: the author's caption, price and turnaround. */
  update: (
    id: string,
    patch: {
      caption?: string;
      price?: { amount_minor: number; currency: string };
      clear_price?: boolean;
      turnaround_days?: number;
      garment_length_cm?: number;
      clear_garment_length?: boolean;
    },
  ) => apiFetch<Post>(`/v1/posts/${id}`, { method: "PATCH", json: patch }),

  /** DELETE /api/v1/posts/{id} */
  remove: (id: string) =>
    apiFetch<void>(`/v1/posts/${id}`, { method: "DELETE" }),

  /** POST/DELETE /api/v1/posts/{id}/like */
  like: (id: string) =>
    apiFetch<void>(`/v1/posts/${id}/like`, { method: "POST" }),
  unlike: (id: string) =>
    apiFetch<void>(`/v1/posts/${id}/like`, { method: "DELETE" }),

  /** POST/DELETE /api/v1/posts/{id}/save */
  save: (id: string) =>
    apiFetch<void>(`/v1/posts/${id}/save`, { method: "POST" }),
  unsave: (id: string) =>
    apiFetch<void>(`/v1/posts/${id}/save`, { method: "DELETE" }),

  /** POST/DELETE /api/v1/posts/{id}/not-interested: hides the post and lowers similar looks; DELETE is Undo. */
  notInterested: (id: string) =>
    apiFetch<void>(`/v1/posts/${id}/not-interested`, { method: "POST" }),
  undoNotInterested: (id: string) =>
    apiFetch<void>(`/v1/posts/${id}/not-interested`, { method: "DELETE" }),

  /** GET/POST /api/v1/posts/{id}/comments (body ≤500 chars). */
  comments: (id: string, cursor?: string) =>
    apiFetch<Page<Comment>>(
      `/v1/posts/${id}/comments${cursor ? `?cursor=${cursor}` : ""}`,
    ),
  addComment: (id: string, body: string) =>
    apiFetch<Comment>(`/v1/posts/${id}/comments`, {
      method: "POST",
      json: { body },
    }),

  /** POST/DELETE /api/v1/follows/{designer} */
  follow: (designerUsername: string) =>
    apiFetch<void>(`/v1/follows/${designerUsername}`, { method: "POST" }),
  unfollow: (designerUsername: string) =>
    apiFetch<void>(`/v1/follows/${designerUsername}`, { method: "DELETE" }),
};
