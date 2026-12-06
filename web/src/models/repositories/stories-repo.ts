// Stories repository — api.md §2.6: tray, an account's stories, views,
// viewers (author only), delete, reply.
import { apiFetch, type Page } from "@/lib/api";
import type {
  Story,
  StoryTrayItem,
  StoryViewers,
} from "../entities/story";

export const storiesRepo = {
  /** GET /v1/stories/tray — own ring first, then unseen and live. */
  tray: () => apiFetch<Page<StoryTrayItem>>("/v1/stories/tray"),

  /** GET /v1/profiles/{username}/stories — 404 when none or not allowed. */
  forAccount: (username: string) =>
    apiFetch<Page<Story>>(
      `/v1/profiles/${encodeURIComponent(username)}/stories`,
    ),

  /** POST /v1/stories/views — marks seen, idempotent. */
  markSeen: (ids: string[]) =>
    apiFetch<void>("/v1/stories/views", { method: "POST", json: { ids } }),

  /** GET /v1/stories/{id}/viewers — author only. */
  viewers: (id: string) => apiFetch<StoryViewers>(`/v1/stories/${id}/viewers`),

  /** DELETE /v1/stories/{id} — the author removes it at once. */
  remove: (id: string) =>
    apiFetch<void>(`/v1/stories/${id}`, { method: "DELETE" }),

  /** POST /v1/stories/{id}/reply — a reply or a quick reaction. */
  reply: (id: string, input: { body?: string; reaction?: string }) =>
    apiFetch<unknown>(`/v1/stories/${id}/reply`, {
      method: "POST",
      json: input,
    }),
};
