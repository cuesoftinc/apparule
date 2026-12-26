// Stories repository — api.md §2.6: tray, an account's stories, views,
// viewers (author only), delete, reply.
import { ApiError, apiFetch, type Page } from "@/lib/api";
import type {
  Story,
  StoryReaction,
  StoryTrayItem,
  StoryViewerPage,
} from "../entities/story";
import { uuid } from "@/lib/uuid";

export const storiesRepo = {
  /** GET /v1/stories/tray — own ring first, then unseen and live. */
  tray: () => apiFetch<Page<StoryTrayItem>>("/v1/stories/tray"),

  /** GET /v1/profiles/{username}/stories — 404 when none or not allowed reads as an empty list. */
  forAccount: (username: string) =>
    apiFetch<{ items: Story[] }>(
      `/v1/profiles/${encodeURIComponent(username)}/stories`,
    ).catch((e: unknown): { items: Story[] } => {
      if (e instanceof ApiError && (e.status === 404 || e.status === 410)) {
        return { items: [] };
      }
      throw e;
    }),

  /** POST /v1/stories — one story from an uploaded item (api.md §2.6). */
  create: (input: {
    media_id: string;
    audience: "followers" | "everyone";
    text_overlay?: string;
    look_post_id?: string;
  }) =>
    apiFetch<Story>("/v1/stories", {
      method: "POST",
      json: input,
      headers: { "Idempotency-Key": uuid() },
    }),

  /** POST /v1/stories/views — marks seen, idempotent. */
  markSeen: (ids: string[]) =>
    apiFetch<void>("/v1/stories/views", { method: "POST", json: { ids } }),

  /** GET /v1/stories/{id}/viewers — author only. */
  viewers: (id: string) =>
    apiFetch<StoryViewerPage>(`/v1/stories/${id}/viewers`),

  /** DELETE /v1/stories/{id} — the author removes it at once. */
  remove: (id: string) =>
    apiFetch<void>(`/v1/stories/${id}`, { method: "DELETE" }),

  /** POST /v1/stories/{id}/reply — a reply or a quick reaction. */
  reply: (id: string, input: { body?: string; reaction?: StoryReaction }) =>
    apiFetch<unknown>(`/v1/stories/${id}/reply`, {
      method: "POST",
      json: input,
    }),
};
