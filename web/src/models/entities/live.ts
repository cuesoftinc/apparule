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
  playback?: { manifest_url: string };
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
  replay: { state: ReplayState; post_id?: string | null };
}

export interface LiveIngest {
  url: string;
  stream_key: string;
}

export interface LiveStartInput {
  title: string;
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
  host: AccountRef;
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
  };
  share_url: string;
  is_host: boolean;
  host_followed: boolean;
  /** The host shows the guest list to people who have RSVPed. */
  guest_list_visible?: boolean;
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

export interface FashionWeek {
  id: string;
  slug: string;
  name: string;
  city: string;
  country: string;
  starts_on: string;
  ends_on: string;
  cover_url?: string | null;
  runway_count?: number;
  event_count?: number;
  events?: EventItem[];
  runways?: LiveStream[];
}
