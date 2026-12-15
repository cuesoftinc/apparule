// Live, events and fashion weeks repositories — api.md §2.9.
import { apiFetch, type Page } from "@/lib/api";
import type {
  Attendee,
  EventItem,
  EventWrite,
  FashionWeek,
  LiveComment,
  LiveHome,
  LiveIngest,
  LiveLoad,
  LiveStartInput,
  LiveStream,
  LiveSummary,
  RsvpState,
} from "../entities/live";

let keyCounter = 0;
const idempotencyKey = () =>
  `live-${Date.now().toString(36)}-${(keyCounter += 1).toString(36)}`;

export const followRepo = {
  /** POST /follows/{username}: idempotent. */
  follow: (username: string) =>
    apiFetch<void>(`/v1/follows/${username}`, { method: "POST" }),

  /** DELETE /follows/{username} */
  unfollow: (username: string) =>
    apiFetch<void>(`/v1/follows/${username}`, { method: "DELETE" }),
};

export const liveRepo = {
  /** GET /live: live now, upcoming and replays. */
  home: () => apiFetch<LiveHome>("/v1/live"),

  /** GET /live/{id} */
  stream: (id: string) => apiFetch<LiveStream>(`/v1/live/${id}`),

  /** POST /live/{id}/join: counts the viewer once, hands out the playback. */
  join: (id: string) =>
    apiFetch<{
      playback: { manifest_url: string };
      playback_kind?: "hls" | "ll_hls";
      load?: LiveLoad;
    }>(`/v1/live/${id}/join`, {
      method: "POST",
    }),

  /** GET /live/{id}/comments */
  comments: (id: string) =>
    apiFetch<Page<LiveComment>>(`/v1/live/${id}/comments?limit=100`),

  /** POST /live/{id}/comments */
  comment: (id: string, body: string) =>
    apiFetch<LiveComment>(`/v1/live/${id}/comments`, {
      method: "POST",
      json: { body },
    }),

  /** POST /live/{id}/reactions */
  react: (id: string, kind: "heart" | "applause" | "fire", count = 1) =>
    apiFetch<void>(`/v1/live/${id}/reactions`, {
      method: "POST",
      json: { kind, count },
    }),

  /** POST /live: the host opens a stream. */
  create: (body: LiveStartInput) =>
    apiFetch<LiveStream>("/v1/live", {
      method: "POST",
      json: body,
      headers: { "Idempotency-Key": idempotencyKey() },
    }),

  /** POST /live/{id}/ingest */
  ingest: (id: string) =>
    apiFetch<LiveIngest>(`/v1/live/${id}/ingest`, { method: "POST" }),

  /** POST /live/{id}/start */
  start: (id: string) =>
    apiFetch<LiveStream>(`/v1/live/${id}/start`, { method: "POST" }),

  /** POST /live/{id}/end */
  end: (id: string) =>
    apiFetch<LiveStream>(`/v1/live/${id}/end`, { method: "POST" }),

  /** GET /live/{id}/summary: the host, once the stream ended. */
  summary: (id: string) => apiFetch<LiveSummary>(`/v1/live/${id}/summary`),

  /** POST /live/{id}/replay */
  publishReplay: (id: string) =>
    apiFetch<{ id: string; playback_state: string }>(`/v1/live/${id}/replay`, {
      method: "POST",
    }),

  /** PUT /posts/{id}/hidden: the host hides a replay from viewers or shows it again. */
  setReplayHidden: (postId: string, hidden: boolean) =>
    apiFetch<{ post_id: string; hidden: boolean }>(
      `/v1/posts/${postId}/hidden`,
      { method: "PUT", json: { hidden } },
    ),

  /** DELETE /posts/{id}: the replay goes for good; the recording can be posted again. */
  deleteReplay: (postId: string) =>
    apiFetch<void>(`/v1/posts/${postId}`, { method: "DELETE" }),

  /** POST /live/{id}/slow-mode */
  slowMode: (id: string, seconds: number) =>
    apiFetch<LiveStream>(`/v1/live/${id}/slow-mode`, {
      method: "POST",
      json: { seconds },
    }),
};

export interface EventListQuery {
  city?: string;
  fashionWeek?: string;
  from?: string;
  to?: string;
  /** Only the signed-in host's own events, drafts and past ones included. */
  mine?: boolean;
  cursor?: string | null;
}

export const eventsRepo = {
  /** GET /events?from&to&fashion_week&city&cursor */
  list: (q: EventListQuery = {}) => {
    const query = new URLSearchParams();
    if (q.city) query.set("city", q.city);
    if (q.fashionWeek) query.set("fashion_week", q.fashionWeek);
    if (q.from) query.set("from", q.from);
    if (q.to) query.set("to", q.to);
    if (q.mine) query.set("mine", "true");
    if (q.cursor) query.set("cursor", q.cursor);
    const text = query.toString();
    return apiFetch<Page<EventItem>>(`/v1/events${text ? `?${text}` : ""}`);
  },

  /** GET /events/{id} */
  get: (id: string) => apiFetch<EventItem>(`/v1/events/${id}`),

  /** POST /events: a draft. */
  create: (body: EventWrite) =>
    apiFetch<EventItem>("/v1/events", { method: "POST", json: body }),

  /** PATCH /events/{id} (status: published | cancelled included). */
  update: (
    id: string,
    body: Partial<EventWrite> & { status?: "published" | "cancelled" },
  ) => apiFetch<EventItem>(`/v1/events/${id}`, { method: "PATCH", json: body }),

  /** DELETE /events/{id}: a draft only. */
  remove: (id: string) =>
    apiFetch<void>(`/v1/events/${id}`, { method: "DELETE" }),

  /** POST /events/{id}/rsvp */
  rsvp: (id: string, state: RsvpState) =>
    apiFetch<EventItem>(`/v1/events/${id}/rsvp`, {
      method: "POST",
      json: { state, remind: true },
    }),

  /** DELETE /events/{id}/rsvp */
  unrsvp: (id: string) =>
    apiFetch<EventItem>(`/v1/events/${id}/rsvp`, { method: "DELETE" }),

  /** GET /events/{id}/attendees?state= : the host's guest list. */
  attendees: (id: string, state: RsvpState, cursor?: string) =>
    apiFetch<Page<Attendee>>(
      `/v1/events/${id}/attendees?state=${state}${cursor ? `&cursor=${encodeURIComponent(cursor)}` : ""}`,
    ),
};

export const fashionWeeksRepo = {
  /** GET /fashion-weeks */
  list: () => apiFetch<{ items: FashionWeek[] }>("/v1/fashion-weeks"),

  /** GET /fashion-weeks/{slug} */
  get: (slug: string) => apiFetch<FashionWeek>(`/v1/fashion-weeks/${slug}`),
};
