// Reels repository — api.md §2.7: the two ranked lists, engagement, repost,
// share, batched views and the comment threads of a Reel.
import { apiFetch, type Page } from "@/lib/api";
import type {
  Reel,
  ReelComment,
  ReelsTab,
  RepostResult,
} from "../entities/reel";
import { isReelShape, type PostOrReel } from "./post-or-reel";

export interface ReelView {
  post_id: string;
  watched_ms: number;
}

export const reelsRepo = {
  /** GET /v1/posts/{id}: the Reel a link names; null when the id is a photo look. */
  get: async (id: string): Promise<Reel | null> => {
    const item = await apiFetch<PostOrReel>(`/v1/posts/${id}`);
    return isReelShape(item) ? item : null;
  },

  /** GET /v1/reels (For You) or /v1/reels/following. */
  list: (tab: ReelsTab, cursor?: string | null, limit = 6) => {
    const query = new URLSearchParams({ limit: String(limit) });
    if (cursor) query.set("cursor", cursor);
    const path = tab === "following" ? "/v1/reels/following" : "/v1/reels";
    return apiFetch<Page<Reel>>(`${path}?${query.toString()}`);
  },

  /** POST /v1/posts with `kind: "reel"`: answers 202, the Reel is processing. */
  create: (input: {
    media_id: string;
    caption?: string;
    look_post_id?: string;
    duration_ms: number;
  }) =>
    apiFetch<Reel>("/v1/posts", {
      method: "POST",
      json: {
        kind: "reel",
        caption: input.caption,
        look_post_id: input.look_post_id,
        duration_ms: input.duration_ms,
        media: [{ media_id: input.media_id, alt_text: input.caption ?? "" }],
      },
    }),

  like: (id: string) =>
    apiFetch<void>(`/v1/posts/${id}/like`, { method: "POST" }),
  unlike: (id: string) =>
    apiFetch<void>(`/v1/posts/${id}/like`, { method: "DELETE" }),
  save: (id: string) =>
    apiFetch<void>(`/v1/posts/${id}/save`, { method: "POST" }),
  unsave: (id: string) =>
    apiFetch<void>(`/v1/posts/${id}/save`, { method: "DELETE" }),

  repost: (id: string) =>
    apiFetch<RepostResult>(`/v1/posts/${id}/repost`, { method: "POST" }),
  unrepost: (id: string) =>
    apiFetch<RepostResult>(`/v1/posts/${id}/repost`, { method: "DELETE" }),

  /** POST /v1/posts/{id}/share: counts one share. */
  share: (id: string) =>
    apiFetch<{ share_count: number }>(`/v1/posts/${id}/share`, {
      method: "POST",
    }),

  follow: (username: string) =>
    apiFetch<void>(`/v1/follows/${username}`, { method: "POST" }),
  unfollow: (username: string) =>
    apiFetch<void>(`/v1/follows/${username}`, { method: "DELETE" }),

  /** POST /v1/posts/{id}/views: at most 20 a call, 204 always. */
  views: (views: ReelView[]) => {
    const first = views[0];
    if (!first) return Promise.resolve();
    return apiFetch<void>(`/v1/posts/${first.post_id}/views`, {
      method: "POST",
      json: { views: views.slice(0, 20) },
    });
  },

  comments: (id: string, cursor?: string | null) =>
    apiFetch<Page<ReelComment>>(
      `/v1/posts/${id}/comments${cursor ? `?cursor=${cursor}` : ""}`,
    ),
  addComment: (id: string, body: string, parentId?: string | null) =>
    apiFetch<ReelComment>(`/v1/posts/${id}/comments`, {
      method: "POST",
      json: { body, ...(parentId ? { parent_id: parentId } : {}) },
    }),
  deleteComment: (commentId: string) =>
    apiFetch<void>(`/v1/comments/${commentId}`, { method: "DELETE" }),
  likeComment: (commentId: string) =>
    apiFetch<ReelComment>(`/v1/comments/${commentId}/like`, {
      method: "POST",
    }),
  unlikeComment: (commentId: string) =>
    apiFetch<ReelComment>(`/v1/comments/${commentId}/like`, {
      method: "DELETE",
    }),
};
