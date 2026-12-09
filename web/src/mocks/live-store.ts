// Live mock store — the TEST_MODE stand-in for api.md §2.9: streams, events
// and fashion weeks over a handful of seeded hosts. Its own module singleton
// beside the main store. Only designers aged 18 and over host; every account
// reads.
import type { Page } from "@/lib/api";
import type {
  AccountRef,
  Attendee,
  EventItem,
  EventStatus,
  EventWrite,
  FashionWeek,
  LiveComment,
  LiveHome,
  LiveIngest,
  LiveStartInput,
  LiveStream,
  LiveSummary,
  ReplayState,
  RsvpState,
} from "@/models/entities/live";
import { MockApiError } from "./http";
import { getStore } from "./store";

const KEY = Symbol.for("apparule.mock-live-store");
const DAY = 86_400_000;
const HOUR = 3_600_000;
/** A replay finishes processing this long after the stream ended. */
export const REPLAY_DELAY_MS = 3_000;

const person = (
  username: string,
  display_name: string,
  avatar_url: string,
  is_designer = false,
): AccountRef => ({
  id: `acc-${username}`,
  username,
  display_name,
  avatar_url,
  is_designer,
});

const HOSTS = {
  zainab: person(
    "atelier.zainab",
    "Atelier Zainab",
    "/landing/gele-portrait.w480.webp",
    true,
  ),
  ade: person("house.ade", "House of Adé", "/demo/outfit-w17.jpg", true),
  kola: person("kola.studio", "Kola Studio", "/demo/outfit-w10.jpg", true),
};

const GUESTS: AccountRef[] = [
  person("chidi.okafor", "Chidi Okafor", "/reels/avatar-chinedu.ok.jpg"),
  person(
    "nneka.obi",
    "Nneka Obi",
    "/landing/designer-red-gele.w480.webp",
    true,
  ),
  person("tunde.bello", "Tunde Bello", "/reels/avatar-iyabo.asooke.jpg"),
  person("amaka.eze", "Amaka Eze", "/reels/avatar-atelier.ifeoma.jpg"),
  person(
    "zainab.musa",
    "Zainab Musa",
    "/landing/gele-portrait.w480.webp",
    true,
  ),
  person(
    "folake.adeyemi",
    "Folake Adeyemi",
    "/landing/look-iro-buba.w480.webp",
  ),
  person("emeka.eze", "Emeka Eze", "/reels/avatar-aisha.garba.atelier.jpg"),
  person("ife.adewale", "Ife Adewale", "/reels/avatar-kemi.asoebi.jpg", true),
];

/** Said Interested, so they list under that tab. */
const INTERESTED: AccountRef[] = [
  person("kemi.alabi", "Kemi Alabi", "/landing/look-iro-buba.w480.webp"),
  person("seun.ojo", "Seun Ojo", "/reels/avatar-chinedu.ok.jpg"),
  person("ada.nwosu", "Ada Nwosu", "/reels/avatar-atelier.ifeoma.jpg"),
  person("bola.taiwo", "Bola Taiwo", "/landing/gele-portrait.w480.webp"),
];

const GUEST_CITY: Record<string, string> = {
  "chidi.okafor": "Lagos",
  "nneka.obi": "Abuja",
  "tunde.bello": "Ibadan",
  "amaka.eze": "London",
  "zainab.musa": "Kano",
  "folake.adeyemi": "Lagos",
  "emeka.eze": "Accra",
  "ife.adewale": "Lagos",
  "kemi.alabi": "Lagos",
  "seun.ojo": "Abuja",
  "ada.nwosu": "Enugu",
  "bola.taiwo": "Ibadan",
};

const COVER = {
  suit: "/landing/look-ankara-suit.w960.webp",
  agbada: "/demo/outfit-w17.jpg",
  show: "/landing/fashion-weeks/lagos-fashion-week.webp",
  walk: "/landing/look-red-carpet.w960.webp",
  gele: "/landing/designer-red-gele.w960.webp",
  couple: "/landing/couple-agbada.w960.webp",
  nigeria: "/landing/fashion-weeks/nigeria-fashion-week.webp",
  edo: "/landing/fashion-weeks/edo-carnival.webp",
};

interface StoredStream {
  stream: LiveStream;
  /** Listed on GET /live (a hidden stream is reachable by its id). */
  listed: boolean;
  /** The fashion week a scheduled runway belongs to. */
  week?: string;
  comments: LiveComment[];
  ended_at: number | null;
  hearts: number;
  unique: number;
  peak: number;
  replay: {
    state: ReplayState;
    post_id: string | null;
    asked_at: number | null;
  };
  cut: boolean;
  key_issued: boolean;
}

interface StoredEvent {
  event: EventItem;
  rsvps: Map<string, RsvpState>;
  guests: Attendee[];
  followed_by: Set<string>;
}

const iso = (ms: number) => new Date(ms).toISOString();

function startOfDay(ms: number, hourUtc: number): number {
  const d = new Date(ms);
  d.setUTCHours(hourUtc, 0, 0, 0);
  return d.getTime();
}

function seedStreams(now: number): StoredStream[] {
  const crowd = (id: string, host: AccountRef): LiveComment[] => [
    {
      id: `${id}-c1`,
      author: GUESTS[0],
      body: "That Ankara suit is beautiful, how long to make it?",
      created_at: iso(now - 3 * 60_000),
    },
    {
      id: `${id}-c2`,
      author: host,
      body: "Five days, cut to your measurements.",
      created_at: iso(now - 2 * 60_000),
    },
    {
      id: `${id}-c3`,
      author: GUESTS[1],
      body: "Is it priced in pounds too?",
      created_at: iso(now - 60_000),
    },
  ];
  const base = (
    id: string,
    host: AccountRef,
    title: string,
    cover: string,
    viewers: number,
    status: LiveStream["status"],
    extra: Partial<LiveStream> = {},
  ): StoredStream => ({
    stream: {
      id,
      host,
      title,
      status,
      cover_url: cover,
      event_id: null,
      scheduled_at: null,
      started_at: status === "live" ? iso(now - 42 * 60_000) : null,
      viewers,
      followed: false,
      look_post_id: null,
      comments_enabled: true,
      comments_slow_mode_s: 3,
      reactions: { heart: 4100, applause: 600, fire: 320 },
      ...extra,
    },
    listed: true,
    comments: status === "live" ? crowd(id, host) : [],
    ended_at: null,
    hearts: 0,
    unique: viewers,
    peak: viewers,
    replay: { state: "none", post_id: null, asked_at: null },
    cut: false,
    key_issued: false,
  });
  const zainab = base(
    "live-zainab-fittings",
    HOSTS.zainab,
    "Ankara Fittings Live",
    COVER.suit,
    1200,
    "live",
    {
      look_post_id: "post-ankara-gown",
      look: {
        post_id: "post-ankara-gown",
        title: "Ankara Suit",
        price_minor: 8500,
        currency: "GBP",
      },
    },
  );
  const ade = base(
    "live-ade-aso-oke",
    HOSTS.ade,
    "Aso Oke Runway Show",
    COVER.agbada,
    864,
    "live",
  );
  const upcoming = base(
    "live-zainab-runway",
    HOSTS.zainab,
    "Opening Runway",
    COVER.suit,
    0,
    "scheduled",
    { scheduled_at: iso(now + 3 * DAY) },
  );
  upcoming.listed = false;
  upcoming.week = "africa-fashion-week-nigeria";
  upcoming.stream.scheduled_at = iso(startOfDay(now + 6 * DAY, 18));
  const showcase = base(
    "live-ade-showcase",
    HOSTS.ade,
    "Aso Oke Showcase",
    COVER.agbada,
    0,
    "scheduled",
    { scheduled_at: iso(startOfDay(now + 7 * DAY, 18)) },
  );
  showcase.listed = false;
  showcase.week = "africa-fashion-week-nigeria";
  return [zainab, ade, upcoming, showcase];
}

const venue = (name: string, city: string, country: string) => ({
  name,
  city,
  country,
});

function seedEvents(now: number): StoredEvent[] {
  const day = (n: number, hour: number) => {
    const d = new Date(now + n * DAY);
    d.setUTCHours(hour, 0, 0, 0);
    return d.getTime();
  };
  const make = (
    id: string,
    title: string,
    host: AccountRef,
    cover: string,
    startMs: number,
    place: ReturnType<typeof venue>,
    going: number,
    interested: number,
    extra: Partial<EventItem> = {},
  ): StoredEvent => ({
    event: {
      id,
      kind: "runway_show",
      title,
      description:
        "An evening of Ankara, aso oke and bridal looks from twelve Lagos studios, with a runway show at 8 PM and live fittings after.",
      cover_url: cover,
      starts_at: iso(startMs),
      ends_at: iso(startMs + 3 * HOUR),
      timezone: "Africa/Lagos",
      venue: place,
      online: false,
      host,
      status: "published",
      going_count: going,
      interested_count: interested,
      share_url: `/e/${id}`,
      is_host: false,
      host_followed: false,
      guest_list_visible: true,
      ...extra,
    },
    rsvps: new Map(),
    guests: [],
    followed_by: new Set(),
  });
  const events = [
    make(
      "evt-ankara-night-market",
      "Ankara Night Market",
      HOSTS.kola,
      COVER.show,
      day(1, 18),
      venue("Landmark Centre", "Lagos", "Nigeria"),
      128,
      342,
    ),
    make(
      "evt-aso-oke-open-studio",
      "Aso Oke Open Studio",
      HOSTS.ade,
      COVER.agbada,
      day(9, 10),
      venue("House of Adé", "Ibadan", "Nigeria"),
      64,
      120,
    ),
    make(
      "evt-bridal-capsule-preview",
      "Bridal Capsule Preview",
      HOSTS.zainab,
      COVER.gele,
      day(14, 16),
      venue("Atelier Zainab", "Abuja", "Nigeria"),
      41,
      88,
    ),
    make(
      "evt-lagos-london-popup",
      "Lagos to London Pop-Up",
      HOSTS.kola,
      COVER.walk,
      day(15, 12),
      venue("Shoreditch", "London", "United Kingdom"),
      92,
      150,
    ),
    make(
      "evt-kente-night-market",
      "Kente Night Market",
      HOSTS.ade,
      COVER.suit,
      day(22, 18),
      venue("Osu", "Accra", "Ghana"),
      57,
      96,
    ),
    make(
      "evt-lagos-designers-popup",
      "Lagos Designers Pop-Up",
      HOSTS.kola,
      COVER.couple,
      day(6, 12),
      venue("Eko Hotel", "Lagos", "Nigeria"),
      128,
      210,
      {
        fashion_week: {
          id: "fw-1",
          slug: "africa-fashion-week-nigeria",
          name: "Africa Fashion Week Nigeria",
        },
      },
    ),
  ];
  for (const e of events) {
    e.guests = [
      ...GUESTS.map((account) => ({ account, state: "going" as const })),
      ...INTERESTED.map((account) => ({
        account,
        state: "interested" as const,
      })),
    ].map(({ account, state }, i) => ({
      account,
      state,
      created_at: iso(now - (i + 1) * HOUR),
      followed: !account.is_designer,
      city: GUEST_CITY[account.username],
    }));
  }
  return events;
}

function seedWeeks(now: number): FashionWeek[] {
  const ymd = (ms: number) => iso(ms).slice(0, 10);
  return [
    {
      id: "fw-1",
      slug: "africa-fashion-week-nigeria",
      name: "Africa Fashion Week Nigeria",
      city: "Lagos",
      country: "Nigeria",
      starts_on: ymd(now + 6 * DAY),
      ends_on: ymd(now + 7 * DAY),
      cover_url: COVER.nigeria,
      runway_count: 4,
      event_count: 3,
    },
    {
      id: "fw-2",
      slug: "edo-carnival",
      name: "Edo Carnival",
      city: "Benin City",
      country: "Nigeria",
      starts_on: ymd(now + 7 * DAY),
      ends_on: ymd(now + 20 * DAY),
      cover_url: COVER.edo,
      runway_count: 2,
      event_count: 6,
    },
    {
      id: "fw-3",
      slug: "accra-fashion-week",
      name: "Accra Fashion Week",
      city: "Accra",
      country: "Ghana",
      starts_on: ymd(now + 30 * DAY),
      ends_on: ymd(now + 33 * DAY),
      cover_url: "/landing/fashion-weeks/accra-fashion-week.webp",
      runway_count: 3,
      event_count: 4,
    },
  ];
}

export class LiveStore {
  private streams: StoredStream[];
  private events: StoredEvent[];
  private weeks: FashionWeek[];
  private counter = 100;
  private followed = new Map<string, Set<string>>();

  constructor(readonly now: () => number = () => Date.now()) {
    const at = this.now();
    this.streams = seedStreams(at);
    this.events = seedEvents(at);
    this.weeks = seedWeeks(at);
    this.followed.set(
      "kiki.adeyemi",
      new Set([HOSTS.zainab.username, HOSTS.ade.username]),
    );
  }

  // -- people ---------------------------------------------------------------

  knowsHost(username: string): boolean {
    return (
      Object.values(HOSTS).some((h) => h.username === username) ||
      GUESTS.concat(INTERESTED).some((g) => g.username === username)
    );
  }

  setFollow(viewer: string, username: string, on: boolean) {
    const set = this.followed.get(viewer) ?? new Set<string>();
    if (on) set.add(username);
    else set.delete(username);
    this.followed.set(viewer, set);
  }

  private follows(viewer: string, username: string): boolean {
    return this.followed.get(viewer)?.has(username) ?? false;
  }

  private ref(username: string): AccountRef {
    const account = getStore().accountByUsername(username);
    return {
      id: account.id,
      username: account.username,
      display_name: account.display_name,
      avatar_url: account.avatar_url,
      is_designer: account.designer.enabled,
    };
  }

  /** Designers aged 18 and over host streams and events (D72, D73). */
  private host(username: string, what: "live" | "events"): AccountRef {
    const account = getStore().accountByUsername(username);
    if (!account.designer.enabled || account.age_band === "13_17") {
      throw new MockApiError("forbidden", "Hosting is for designers", 403, {
        reason: account.age_band === "13_17" ? "minor" : "designer_required",
        for: what,
      });
    }
    return this.ref(username);
  }

  // -- live -----------------------------------------------------------------

  private find(id: string): StoredStream {
    const found = this.streams.find((s) => s.stream.id === id);
    if (!found) throw new MockApiError("not_found", "Stream not found", 404);
    return found;
  }

  private view(viewer: string, s: StoredStream): LiveStream {
    return {
      ...JSON.parse(JSON.stringify(s.stream)),
      followed: this.follows(viewer, s.stream.host.username),
    } as LiveStream;
  }

  /** A blocked pair never sees each other's live or events (D81). */
  private hidden(viewer: string, host: string): boolean {
    return getStore().blockedEither(viewer, host);
  }

  home(viewer: string): LiveHome {
    const open = this.streams.filter(
      (s) => s.listed && !this.hidden(viewer, s.stream.host.username),
    );
    const now = open
      .filter((s) => s.stream.status === "live")
      .map((s) => this.view(viewer, s))
      .sort((a, b) => Number(b.followed) - Number(a.followed));
    const upcoming = open
      .filter((s) => s.stream.status === "scheduled")
      .map((s) => this.view(viewer, s));
    const replays = this.streams
      .filter(
        (s) =>
          s.replay.state === "published" &&
          s.listed &&
          !this.hidden(viewer, s.stream.host.username),
      )
      .map((s) => ({
        id: s.replay.post_id ?? s.stream.id,
        caption: s.stream.title,
        designer: s.stream.host,
        view_count: s.unique,
        created_at: iso(s.ended_at ?? this.now()),
        playback: { poster_url: s.stream.cover_url },
      }));
    return { now, upcoming, replays };
  }

  stream(viewer: string, id: string): LiveStream {
    const s = this.find(id);
    if (this.hidden(viewer, s.stream.host.username)) {
      throw new MockApiError("not_found", "Live not found", 404);
    }
    if (s.stream.status === "cut") {
      throw new MockApiError("live_ended", "This live has ended", 410);
    }
    return this.view(viewer, s);
  }

  join(viewer: string, id: string): { playback: { manifest_url: string } } {
    const s = this.find(id);
    if (s.stream.status === "ended" || s.stream.status === "cut") {
      throw new MockApiError("live_ended", "This live has ended", 410);
    }
    if (s.stream.status !== "live") {
      throw new MockApiError("stream_not_ready", "Not live yet", 409);
    }
    if (viewer !== s.stream.host.username) {
      s.stream.viewers += 1;
      s.unique += 1;
      s.peak = Math.max(s.peak, s.stream.viewers);
    }
    return { playback: { manifest_url: `/mock/live/${id}/index.m3u8` } };
  }

  comments(id: string, limit: number): Page<LiveComment> {
    const s = this.find(id);
    return {
      items: JSON.parse(JSON.stringify(s.comments.slice(-limit))),
      next_cursor: null,
    };
  }

  comment(viewer: string, id: string, body: string): LiveComment {
    const s = this.find(id);
    if (!s.stream.comments_enabled) {
      throw new MockApiError("comments_off", "Comments are off", 409);
    }
    if (s.stream.status !== "live") {
      throw new MockApiError("live_ended", "This live has ended", 410);
    }
    const text = body.trim();
    if (!text || text.length > 200) {
      throw new MockApiError("validation_failed", "1 to 200 characters", 422);
    }
    const comment: LiveComment = {
      id: `${id}-c${(this.counter += 1)}`,
      author: this.ref(viewer),
      body: text,
      created_at: iso(this.now()),
    };
    s.comments.push(comment);
    return comment;
  }

  react(id: string, count: number) {
    const s = this.find(id);
    s.hearts += count;
    s.stream.reactions = {
      ...s.stream.reactions,
      heart: (s.stream.reactions?.heart ?? 0) + count,
    };
  }

  /** The host opens a stream; one open stream per host. */
  create(viewer: string, body: LiveStartInput): LiveStream {
    const me = this.host(viewer, "live");
    const title = (body.title ?? "").trim();
    if (!title || title.length > 120) {
      throw new MockApiError("validation_failed", "Add a title", 422);
    }
    const open = this.streams.find(
      (s) =>
        s.stream.host.username === viewer &&
        ["preparing", "live"].includes(s.stream.status),
    );
    if (open) {
      throw new MockApiError(
        "live_already_active",
        "You already have a live stream",
        409,
      );
    }
    const id = `live-own-${(this.counter += 1)}`;
    const stored: StoredStream = {
      stream: {
        id,
        host: me,
        title,
        status: "preparing",
        cover_url: COVER.suit,
        event_id: null,
        scheduled_at: null,
        started_at: null,
        viewers: 0,
        followed: false,
        look_post_id: body.look_post_id ?? null,
        comments_enabled: body.allow_comments !== false,
        comments_slow_mode_s: 3,
        reactions: { heart: 0, applause: 0, fire: 0 },
      },
      listed: true,
      comments: [],
      ended_at: null,
      hearts: 0,
      unique: 0,
      peak: 0,
      replay: { state: "none", post_id: null, asked_at: null },
      cut: false,
      key_issued: false,
    };
    this.streams.push(stored);
    return this.view(viewer, stored);
  }

  private own(viewer: string, id: string): StoredStream {
    const s = this.find(id);
    if (s.stream.host.username !== viewer) {
      throw new MockApiError("forbidden", "Not your stream", 403);
    }
    return s;
  }

  ingest(viewer: string, id: string): LiveIngest {
    const s = this.own(viewer, id);
    if (s.stream.status === "ended" || s.stream.status === "cut") {
      throw new MockApiError("live_ended", "This live has ended", 410);
    }
    s.key_issued = true;
    return { url: "rtmps://live.apparule.test/app", stream_key: "mock-key" };
  }

  start(viewer: string, id: string): LiveStream {
    const s = this.own(viewer, id);
    if (!s.key_issued) {
      throw new MockApiError("stream_not_ready", "No encoder yet", 409);
    }
    if (s.stream.status === "preparing") {
      s.stream.status = "live";
      s.stream.started_at = iso(this.now());
      s.stream.viewers = 1200;
      s.unique = 2400;
      s.peak = 1400;
      s.stream.reactions = { heart: 4100, applause: 600, fire: 320 };
      s.comments = [
        {
          id: `${id}-c1`,
          author: GUESTS[0],
          body: "That Ankara suit is beautiful, how long to make it?",
          created_at: iso(this.now()),
        },
        {
          id: `${id}-c2`,
          author: s.stream.host,
          body: "Five days, cut to your measurements.",
          created_at: iso(this.now()),
        },
      ];
    }
    return this.view(viewer, s);
  }

  end(viewer: string, id: string): LiveStream {
    const s = this.own(viewer, id);
    if (s.stream.status === "live" || s.stream.status === "preparing") {
      s.stream.status = "ended";
      s.ended_at = this.now();
      s.replay = { state: "processing", post_id: null, asked_at: null };
    }
    return this.view(viewer, s);
  }

  summary(viewer: string, id: string): LiveSummary {
    const s = this.own(viewer, id);
    if (s.stream.status !== "ended" && s.stream.status !== "cut") {
      throw new MockApiError("live_not_ended", "Still live", 409);
    }
    const ended = s.ended_at ?? this.now();
    if (
      s.replay.state === "processing" &&
      this.now() - ended >= REPLAY_DELAY_MS
    ) {
      s.replay.state = s.replay.asked_at !== null ? "published" : "ready";
      if (s.replay.state === "published") s.replay.post_id = `post-${id}`;
    }
    const started = s.stream.started_at
      ? Date.parse(s.stream.started_at)
      : ended;
    return {
      status: s.cut ? "cut" : "ended",
      started_at: iso(started),
      ended_at: iso(ended),
      duration_s: Math.max(0, Math.round((ended - started) / 1000)),
      peak_viewers: s.peak,
      unique_viewers: s.unique,
      comment_count: s.comments.length,
      heart_count: s.stream.reactions?.heart ?? 0,
      new_followers: s.unique > 0 ? 86 : 0,
      replay: { state: s.replay.state, post_id: s.replay.post_id },
    };
  }

  publishReplay(viewer: string, id: string) {
    const s = this.own(viewer, id);
    if (s.cut || s.replay.state === "none") {
      throw new MockApiError(
        "recording_unavailable",
        "There is no recording",
        409,
      );
    }
    if (s.replay.state === "published") return;
    s.replay.asked_at = this.now();
    if (s.replay.state === "ready") {
      s.replay.state = "processing";
      s.ended_at = this.now();
    }
    return { id: `post-${id}`, playback_state: "processing" };
  }

  slowMode(viewer: string, id: string, seconds: number): LiveStream {
    const s = this.own(viewer, id);
    s.stream.comments_slow_mode_s = Math.min(30, Math.max(0, seconds));
    return this.view(viewer, s);
  }

  // -- events ---------------------------------------------------------------

  private findEvent(id: string): StoredEvent {
    const found = this.events.find((e) => e.event.id === id);
    if (!found) throw new MockApiError("not_found", "Event not found", 404);
    return found;
  }

  private eventView(viewer: string, e: StoredEvent): EventItem {
    const copy = JSON.parse(JSON.stringify(e.event)) as EventItem;
    const mine = e.rsvps.get(viewer);
    const live = this.streams.find(
      (s) => s.stream.event_id === e.event.id && s.stream.status === "live",
    );
    return {
      ...copy,
      is_host: copy.host.username === viewer,
      host_followed: this.follows(viewer, copy.host.username),
      my_rsvp: mine ? { state: mine, remind: true } : undefined,
      live: live
        ? {
            stream_id: live.stream.id,
            status: "live",
            started_at: live.stream.started_at,
            viewers: live.stream.viewers,
          }
        : undefined,
    };
  }

  listEvents(
    viewer: string,
    q: {
      city?: string | null;
      week?: string | null;
      from?: string | null;
      to?: string | null;
    },
    cursor: string | null,
    limit: number,
  ): Page<EventItem> {
    let rows = this.events
      .map((e) => e.event)
      .filter((e) => e.status === "published" || e.host.username === viewer)
      .filter((e) => !this.hidden(viewer, e.host.username))
      .filter((e) => getStore().discoverableBy(viewer, e.host.username));
    if (q.city) rows = rows.filter((e) => e.venue?.city === q.city);
    if (q.week) rows = rows.filter((e) => e.fashion_week?.slug === q.week);
    if (q.from) rows = rows.filter((e) => e.starts_at >= q.from!);
    if (q.to) rows = rows.filter((e) => e.starts_at <= q.to!);
    rows = [...rows].sort((a, b) => a.starts_at.localeCompare(b.starts_at));
    const offset = cursor ? Number(cursor) || 0 : 0;
    const slice = rows.slice(offset, offset + limit);
    return {
      items: slice.map((e) => this.eventView(viewer, this.findEvent(e.id))),
      next_cursor: offset + limit < rows.length ? String(offset + limit) : null,
    };
  }

  event(viewer: string, id: string): EventItem {
    const e = this.findEvent(id);
    if (
      (e.event.status === "draft" && e.event.host.username !== viewer) ||
      this.hidden(viewer, e.event.host.username)
    ) {
      throw new MockApiError("not_found", "Event not found", 404);
    }
    return this.eventView(viewer, e);
  }

  createEvent(viewer: string, body: EventWrite): EventItem {
    const me = this.host(viewer, "events");
    const title = (body.title ?? "").trim();
    if (!title) {
      throw new MockApiError("validation_failed", "Add an event name", 422, {
        field: "title",
      });
    }
    if (
      Date.parse(body.starts_at) < this.now() ||
      Date.parse(body.ends_at) < this.now()
    ) {
      throw new MockApiError(
        "event_in_past",
        "Pick a time in the future",
        422,
        {
          field: "starts_at",
        },
      );
    }
    const week = body.fashion_week
      ? this.weeks.find((w) => w.slug === body.fashion_week)
      : undefined;
    const id = `evt-own-${(this.counter += 1)}`;
    const stored: StoredEvent = {
      event: {
        id,
        kind: body.kind,
        title,
        description: body.description ?? "",
        cover_url: COVER.show,
        starts_at: body.starts_at,
        ends_at: body.ends_at,
        timezone: body.timezone,
        venue: body.venue,
        online: body.online ?? false,
        host: me,
        fashion_week: week
          ? { id: week.id, slug: week.slug, name: week.name }
          : undefined,
        status: "published",
        going_count: 0,
        interested_count: 0,
        share_url: `/e/${id}`,
        is_host: true,
        host_followed: false,
        guest_list_visible: body.guest_list_visible !== false,
      },
      rsvps: new Map(),
      guests: [],
      followed_by: new Set(),
    };
    this.events.push(stored);
    return this.eventView(viewer, stored);
  }

  patchEvent(
    viewer: string,
    id: string,
    patch: { status?: EventStatus },
  ): EventItem {
    const e = this.findEvent(id);
    if (e.event.host.username !== viewer) {
      throw new MockApiError("forbidden", "Not your event", 403);
    }
    if (patch.status) e.event.status = patch.status;
    return this.eventView(viewer, e);
  }

  rsvp(viewer: string, id: string, state: RsvpState | null): EventItem {
    const e = this.findEvent(id);
    if (e.event.status === "cancelled") {
      throw new MockApiError(
        "event_cancelled",
        "This event was cancelled",
        409,
      );
    }
    if (Date.parse(e.event.ends_at) < this.now()) {
      throw new MockApiError("event_ended", "This event has ended", 409);
    }
    const before = e.rsvps.get(viewer);
    if (before === "going") e.event.going_count -= 1;
    if (before === "interested") e.event.interested_count -= 1;
    if (state === null) e.rsvps.delete(viewer);
    else {
      e.rsvps.set(viewer, state);
      if (state === "going") e.event.going_count += 1;
      else e.event.interested_count += 1;
    }
    return this.eventView(viewer, e);
  }

  attendees(viewer: string, id: string, state: RsvpState): Page<Attendee> {
    const e = this.findEvent(id);
    if (e.event.host.username !== viewer) {
      throw new MockApiError("not_found", "Event not found", 404);
    }
    const items = e.guests
      .filter((g) => g.state === state)
      .map((g) => ({
        ...g,
        followed: g.followed || this.follows(viewer, g.account.username),
      }));
    return { items: JSON.parse(JSON.stringify(items)), next_cursor: null };
  }

  // -- fashion weeks --------------------------------------------------------

  /** The week's runways and events, so its counts always match its page. */
  private weekShows(slug: string) {
    return {
      events: this.events.filter((e) => e.event.fashion_week?.slug === slug),
      runways: this.streams.filter(
        (s) => s.week === slug && s.stream.status === "scheduled",
      ),
    };
  }

  fashionWeeks(): FashionWeek[] {
    return this.weeks.map((week) => {
      const { events, runways } = this.weekShows(week.slug);
      return {
        ...JSON.parse(JSON.stringify(week)),
        runway_count: runways.length,
        event_count: events.length,
      };
    });
  }

  fashionWeek(viewer: string, slug: string): FashionWeek {
    const week = this.weeks.find((w) => w.slug === slug);
    if (!week) throw new MockApiError("not_found", "Not found", 404);
    const shows = this.weekShows(slug);
    const events = shows.events
      .filter((e) => getStore().discoverableBy(viewer, e.event.host.username))
      .map((e) => this.eventView(viewer, e))
      .sort((a, b) => a.starts_at.localeCompare(b.starts_at));
    const runways = shows.runways.map((s) => this.view(viewer, s));
    return {
      ...JSON.parse(JSON.stringify(week)),
      runway_count: runways.length,
      event_count: events.length,
      events,
      runways,
    };
  }
}

type Holder = { [KEY]?: LiveStore };

export function getLiveStore(): LiveStore {
  const holder = globalThis as unknown as Holder;
  holder[KEY] ??= new LiveStore();
  return holder[KEY];
}

export function resetLiveStore(): LiveStore {
  const holder = globalThis as unknown as Holder;
  holder[KEY] = new LiveStore();
  return holder[KEY];
}
