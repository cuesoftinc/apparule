// Fixed records for the live, events and fashion week tests.
import type {
  Attendee,
  EventItem,
  FashionWeek,
  LiveComment,
  LiveHome,
  LiveStream,
  LiveSummary,
} from "@/models/entities/live";

const host = (username: string, name: string, designer = true) => ({
  id: `acc-${username}`,
  username,
  display_name: name,
  avatar_url: null,
  is_designer: designer,
});

export const zainab = host("atelier.zainab", "Atelier Zainab");
export const ade = host("house.ade", "House of Adé");
export const kola = host("kola.studio", "Kola Studio");

export function stream(patch: Partial<LiveStream> = {}): LiveStream {
  return {
    id: "live-1",
    host: zainab,
    title: "Ankara Fittings Live",
    status: "live",
    cover_url: null,
    event_id: null,
    scheduled_at: null,
    started_at: "2026-12-05T18:00:00.000Z",
    viewers: 1200,
    followed: true,
    look_post_id: null,
    comments_enabled: true,
    comments_slow_mode_s: 3,
    ...patch,
  };
}

export function liveHome(patch: Partial<LiveHome> = {}): LiveHome {
  return {
    now: [
      stream(),
      stream({
        id: "live-2",
        host: ade,
        title: "Aso Oke Runway Show",
        viewers: 864,
      }),
    ],
    upcoming: [],
    replays: [],
    ...patch,
  };
}

export function comment(
  id: string,
  by = zainab,
  body = "Five days, cut to your measurements.",
): LiveComment {
  return { id, author: by, body, created_at: "2026-12-05T18:05:00.000Z" };
}

export function summary(patch: Partial<LiveSummary> = {}): LiveSummary {
  return {
    status: "ended",
    started_at: "2026-12-05T18:00:00.000Z",
    ended_at: "2026-12-05T18:42:18.000Z",
    duration_s: 2538,
    peak_viewers: 1400,
    unique_viewers: 2400,
    comment_count: 318,
    heart_count: 4100,
    new_followers: 86,
    replay: { state: "processing" },
    ...patch,
  };
}

export function event(patch: Partial<EventItem> = {}): EventItem {
  return {
    id: "evt-1",
    kind: "runway_show",
    title: "Ankara Night Market",
    description: "An evening of Ankara, aso oke and bridal looks.",
    cover_url: null,
    starts_at: "2099-12-05T18:00:00.000Z",
    ends_at: "2099-12-05T21:00:00.000Z",
    timezone: "Africa/Lagos",
    venue: { name: "Landmark Centre", city: "Lagos", country: "Nigeria" },
    online: false,
    host: kola,
    status: "published",
    going_count: 128,
    interested_count: 342,
    share_url: "/e/evt-1",
    is_host: false,
    host_followed: false,
    ...patch,
  };
}

export function eventList(): EventItem[] {
  return [
    event(),
    event({
      id: "evt-2",
      title: "Aso Oke Open Studio",
      host: ade,
      venue: { name: "House of Adé", city: "Ibadan", country: "Nigeria" },
      starts_at: "2099-12-13T10:00:00.000Z",
      ends_at: "2099-12-13T13:00:00.000Z",
      going_count: 64,
    }),
    event({
      id: "evt-3",
      title: "Bridal Capsule Preview",
      host: zainab,
      venue: { name: "Atelier Zainab", city: "Abuja", country: "Nigeria" },
      starts_at: "2099-12-18T16:00:00.000Z",
      ends_at: "2099-12-18T19:00:00.000Z",
      going_count: 41,
    }),
  ];
}

export function week(patch: Partial<FashionWeek> = {}): FashionWeek {
  return {
    id: "fw-1",
    slug: "africa-fashion-week-nigeria",
    name: "Africa Fashion Week Nigeria",
    city: "Lagos",
    country: "Nigeria",
    starts_on: "2099-12-12",
    ends_on: "2099-12-13",
    cover_url: null,
    runway_count: 4,
    event_count: 3,
    ...patch,
  };
}

export function attendee(
  username: string,
  name: string,
  patch: Partial<Attendee> & { designer?: boolean } = {},
): Attendee {
  const { designer = false, ...rest } = patch;
  return {
    account: host(username, name, designer),
    state: "going",
    created_at: "2026-12-05T10:00:00.000Z",
    city: "Lagos",
    ...rest,
  };
}
