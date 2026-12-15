// LIVE, EVENT and FASHION WEEK entities — api.md §2.9 (openapi LiveStream,
// Event, FashionWeek, Attendee, LiveSummary); D73, D74, D85 rules.

import type { AccountRef } from "./reel";

export type { AccountRef };

export type LiveStatus = "scheduled" | "preparing" | "live" | "ended" | "cut";

export interface LiveStream {
  id: string;
  host: AccountRef;
  title: string;
  status: LiveStatus;
  cover_url: string | null;
  event_id: string | null;
  scheduled_at: string | null;
  started_at: string | null;
  viewers: number;
  /** The caller follows the host. */
  followed: boolean;
  /** The host's look pinned to the live. */
  look_post_id: string | null;
  comments_enabled: boolean;
  comments_slow_mode_s: number;
  /** The pinned look's card (TEST_MODE; the real API carries the post id). */
  look?: {
    post_id: string;
    title: string;
    price_minor: number | null;
    currency: string;
  };
  reactions?: Record<string, number>;
  /** `unavailable` marks a test stream: its address leads nowhere, so no player is mounted. */
  playback?: { manifest_url: string; unavailable?: boolean };
  /** Free, or ticketed: a ticket holder, the host and staff enter. */
  access?: LiveAccess;
  /** hls, or ll_hls when the provider runs low-latency HLS. */
  playback_kind?: "hls" | "ll_hls";
  /** The room's degrade state; absent reads as normal. */
  load?: LiveLoad;
  /** The look on the runway now (one of the stream's looks). */
  current_look_id?: string | null;
  auto_highlights?: boolean;
}

export type LiveAccess = "free" | "ticketed";

/** How the room narrows under a big audience (api: live load levels). */
export interface LiveLoad {
  level: "normal" | "busy" | "heavy" | "overflow";
  chat: "open" | "followers" | "closed";
  poll_comments_ms: number;
  reaction_batch_ms?: number;
  slow_mode_s: number;
}

/** One look of the running order; Try On and Order This open from it. */
export interface LiveLook {
  id: string;
  post_id: string;
  position: number;
  shown_at: string | null;
  current: boolean;
  caption: string;
  cover_url: string | null;
  designer: AccountRef;
  price_minor: number | null;
  currency: string | null;
  orderable: boolean;
  /** The look has a garment to try on. */
  try_on_ready?: boolean;
}

export type HighlightStatus =
  "requested" | "ready" | "posting" | "posted" | "failed" | "discarded";

/** A clip of a stream, made by the host or picked from the room's pulses. */
export interface LiveHighlight {
  id: string;
  source: "host" | "auto";
  start_s: number;
  end_s: number;
  caption: string;
  status: HighlightStatus;
  post_id: string | null;
  created_at: string;
}

/** A replay is a Reel post of the host's ended live. */
export interface LiveReplay {
  id: string;
  caption: string;
  designer: AccountRef;
  view_count: number;
  created_at: string;
  playback: { poster_url: string | null };
}

export interface LiveHome {
  now: LiveStream[];
  upcoming: LiveStream[];
  replays: LiveReplay[];
}

export interface LiveComment {
  id: string;
  author: AccountRef;
  body: string;
  pinned?: boolean;
  created_at: string;
}

export type ReplayState = "none" | "processing" | "ready" | "published";

export interface LiveSummary {
  status: "ended" | "cut";
  started_at: string;
  ended_at: string;
  duration_s: number;
  peak_viewers: number;
  unique_viewers: number;
  comment_count: number;
  heart_count: number;
  new_followers: number;
  replay: {
    state: ReplayState;
    post_id?: string | null;
    /** The host hid the published replay from viewers. */
    hidden?: boolean;
  };
}

export interface LiveIngest {
  url: string;
  stream_key: string;
  /** An event crew's SRT address and the phone's WHIP address. */
  srt_url?: string;
  webrtc_url?: string;
}

export interface LiveStartInput {
  title: string;
  event_id?: string | null;
  look_post_id?: string | null;
  allow_comments?: boolean;
}

export type EventKind =
  "runway_show" | "fashion_week" | "launch" | "popup" | "workshop";

export interface Venue {
  name: string;
  city: string;
  country: string;
}

export interface FashionWeekRef {
  id: string;
  slug: string;
  name: string;
}

export type EventStatus = "draft" | "published" | "cancelled";
export type RsvpState = "going" | "interested";

export interface EventItem {
  id: string;
  kind: EventKind;
  title: string;
  description: string;
  cover_url: string | null;
  starts_at: string;
  ends_at: string;
  timezone: string;
  venue?: Venue;
  online: boolean;
  /** Absent on a staff event, which has no host account. */
  host?: AccountRef;
  fashion_week?: FashionWeekRef;
  status: EventStatus;
  going_count: number;
  interested_count: number;
  my_rsvp?: { state: RsvpState; remind?: boolean };
  live?: {
    stream_id: string;
    status: string;
    started_at?: string | null;
    viewers?: number;
    /** The published replay this reader may watch, once the stream ended. */
    replay_post_id?: string | null;
  };
  share_url: string;
  is_host: boolean;
  host_followed: boolean;
  /** The host shows who is coming to people who hold a ticket or an RSVP; off until the host turns it on. */
  guest_list_visible?: boolean;
  /** The reader may open the guest list: the host, or a holder when it is on. */
  can_see_guest_list?: boolean;
  /** The press kit is published; a reader who is not the host is offered it (and asks for it) only then. */
  press_kit_published?: boolean;
  /** Tickets on sale for this event; null or absent when none are. */
  ticketing?: EventTicketing | null;
  /** Designers who accepted the host's invite. */
  lineup?: AccountRef[];
  /** The viewer's own invite to this event, when a host invited them. */
  my_invite?: { id: string; state: string } | null;
}

export interface EventTicketing {
  from_minor: number;
  currency: string;
  sold_out: boolean;
  has_tiers: boolean;
}

export interface EventWrite {
  kind: EventKind;
  title: string;
  description?: string;
  starts_at: string;
  ends_at: string;
  timezone: string;
  venue?: Venue;
  online?: boolean;
  fashion_week?: string;
  cover_media_id?: string | null;
  guest_list_visible?: boolean;
}

export interface Attendee {
  account: AccountRef;
  state: RsvpState;
  created_at: string;
  followed?: boolean;
  city?: string;
}

/** The four slots of a week's picture strip (R55), in strip order. */
export type FashionWeekPictureKind =
  "runway" | "front_row" | "pit" | "backstage";

export interface FashionWeekPicture {
  kind: FashionWeekPictureKind;
  url: string;
}

export interface FashionWeek {
  id: string;
  slug: string;
  name: string;
  city: string;
  country: string;
  starts_on: string;
  ends_on: string;
  cover_url?: string | null;
  /** The strip under the caption, in order; filled slots only, on the single-week read. */
  pictures?: FashionWeekPicture[];
  runway_count?: number;
  event_count?: number;
  events?: EventItem[];
  runways?: LiveStream[];
}
