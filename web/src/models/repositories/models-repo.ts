// Models: portfolios, bookings and look tags (contract: organisers and models).
import { apiFetch, type Page } from "@/lib/api";
import type {
  BookingSide,
  BookingState,
  BookingWrite,
  ModelBooking,
  ModelProfile,
  ModelProfileWrite,
  ModelSummary,
  MyModelProfile,
  PortfolioItem,
  PortfolioWrite,
} from "../entities/modelling";
import type { Post } from "../entities/post";
import type { AccountRef } from "../entities/reel";
import { postsRepo } from "./posts-repo";

let keyCounter = 0;
const idempotencyKey = () =>
  `model-${Date.now().toString(36)}-${(keyCounter += 1).toString(36)}`;

const query = (params: Record<string, string | undefined | null>) => {
  const search = new URLSearchParams();
  for (const [key, value] of Object.entries(params)) {
    if (value) search.set(key, value);
  }
  const text = search.toString();
  return text ? `?${text}` : "";
};

export const modelsRepo = {
  /** GET /models?q=&city= */
  list: (params: { q?: string; city?: string; cursor?: string } = {}) =>
    apiFetch<Page<ModelSummary>>(`/v1/models${query(params)}`),

  /** GET /models/{username} */
  get: (username: string) =>
    apiFetch<ModelProfile>(`/v1/models/${encodeURIComponent(username)}`),

  /** GET /models/{username}/tagged-posts */
  taggedPosts: (username: string, cursor?: string) =>
    apiFetch<Page<Post>>(
      `/v1/models/${encodeURIComponent(username)}/tagged-posts${query({ cursor })}`,
    ),

  /** GET /me/model-profile */
  mine: () => apiFetch<MyModelProfile>("/v1/me/model-profile"),

  /** PUT /me/model-profile */
  save: (body: ModelProfileWrite) =>
    apiFetch<MyModelProfile>("/v1/me/model-profile", {
      method: "PUT",
      json: body,
    }),

  /** POST /me/model-profile/portfolio */
  addPortfolio: (body: PortfolioWrite) =>
    apiFetch<PortfolioItem>("/v1/me/model-profile/portfolio", {
      method: "POST",
      json: body,
    }),

  /** DELETE /me/model-profile/portfolio/{id} */
  removePortfolio: (id: string) =>
    apiFetch<void>(`/v1/me/model-profile/portfolio/${id}`, {
      method: "DELETE",
    }),

  /** A portfolio picture goes up as an `event_cover` upload. */
  uploadPicture: (
    image: File,
    onProgress?: (fraction: number) => void,
    onSafetyCheckStarting?: () => void,
  ) =>
    postsRepo.uploadMedia(image, {
      kind: "event_cover",
      onProgress,
      onSafetyCheckStarting,
    }),

  /** POST /models/{username}/bookings (Idempotency-Key). */
  book: (username: string, body: BookingWrite, key = idempotencyKey()) =>
    apiFetch<ModelBooking>(
      `/v1/models/${encodeURIComponent(username)}/bookings`,
      { method: "POST", json: body, headers: { "Idempotency-Key": key } },
    ),

  /** GET /me/bookings?as=&state= */
  bookings: (as: BookingSide, state?: BookingState, cursor?: string) =>
    apiFetch<Page<ModelBooking>>(
      `/v1/me/bookings${query({ as, state, cursor })}`,
    ),

  accept: (id: string) =>
    apiFetch<ModelBooking>(`/v1/bookings/${id}/accept`, { method: "POST" }),

  decline: (id: string) =>
    apiFetch<ModelBooking>(`/v1/bookings/${id}/decline`, { method: "POST" }),

  cancel: (id: string) =>
    apiFetch<ModelBooking>(`/v1/bookings/${id}/cancel`, { method: "POST" }),
};

export const modelTagsRepo = {
  /** PUT /posts/{id}/model-tags: replaces the set. */
  set: (postId: string, usernames: string[]) =>
    apiFetch<{ model_tags: AccountRef[] }>(`/v1/posts/${postId}/model-tags`, {
      method: "PUT",
      json: { usernames },
    }),

  /** DELETE /posts/{id}/model-tags/me: a tagged model removes their own tag. */
  removeMine: (postId: string) =>
    apiFetch<void>(`/v1/posts/${postId}/model-tags/me`, { method: "DELETE" }),
};
