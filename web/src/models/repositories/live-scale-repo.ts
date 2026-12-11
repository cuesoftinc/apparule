// Live at scale repositories: the running order, access and highlights.
import { apiFetch } from "@/lib/api";
import type {
  LiveAccess,
  LiveHighlight,
  LiveLook,
  LiveStream,
} from "../entities/live";

export const liveScaleRepo = {
  /** GET /live/{id}/looks: the show's running order. */
  looks: (id: string) =>
    apiFetch<{ items: LiveLook[] }>(`/v1/live/${id}/looks`).then(
      (r) => r.items,
    ),

  /** PUT /live/{id}/looks: the host sets the running order. */
  setLooks: (id: string, postIds: string[]) =>
    apiFetch<{ items: LiveLook[] }>(`/v1/live/${id}/looks`, {
      method: "PUT",
      json: { post_ids: postIds },
    }).then((r) => r.items),

  /** POST /live/{id}/looks/{look}/show */
  showLook: (id: string, lookId: string) =>
    apiFetch<void>(`/v1/live/${id}/looks/${lookId}/show`, { method: "POST" }),

  /** POST /live/{id}/comments/{cid}/hide: the host removes a comment from the room. */
  hideComment: (id: string, commentId: string) =>
    apiFetch<void>(`/v1/live/${id}/comments/${commentId}/hide`, {
      method: "POST",
    }),

  /** POST /live/{id}/mutes: the viewer can no longer post in this room. */
  mute: (id: string, accountId: string) =>
    apiFetch<void>(`/v1/live/${id}/mutes`, {
      method: "POST",
      json: { account_id: accountId },
    }),

  /** PATCH /live/{id}/settings */
  settings: (
    id: string,
    body: { access?: LiveAccess; auto_highlights?: boolean },
  ) =>
    apiFetch<LiveStream>(`/v1/live/${id}/settings`, {
      method: "PATCH",
      json: body,
    }),

  /** GET /live/{id}/highlights (the host) */
  highlights: (id: string) =>
    apiFetch<{ items: LiveHighlight[] }>(`/v1/live/${id}/highlights`).then(
      (r) => r.items,
    ),

  /** POST /live/{id}/highlights: clip [start_s, end_s] of the stream. */
  clip: (id: string, startS: number, endS: number, caption = "") =>
    apiFetch<LiveHighlight>(`/v1/live/${id}/highlights`, {
      method: "POST",
      json: { start_s: startS, end_s: endS, caption },
    }),

  /** POST /live/{id}/highlights/{hid}/post: a ready clip becomes a reel. */
  postHighlight: (id: string, hid: string) =>
    apiFetch<LiveHighlight>(`/v1/live/${id}/highlights/${hid}/post`, {
      method: "POST",
    }),

  /** DELETE /live/{id}/highlights/{hid} */
  discardHighlight: (id: string, hid: string) =>
    apiFetch<void>(`/v1/live/${id}/highlights/${hid}`, { method: "DELETE" }),
};
