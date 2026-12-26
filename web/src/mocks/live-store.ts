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
  FashionWeekPicture,
  LiveComment,
  LiveHome,
  LiveIngest,
  LiveStartInput,
  LiveStream,
  LiveSummary,
  ReplayState,
  RsvpState,
} from "@/models/entities/live";
import type {
  EventInvite,
  EventSales,
  InviteState,
  IssuedTicket,
  MyEventInvite,
  MyTicket,
  TicketCheckout,
  TicketOrder,
  TicketTier,
  TicketTierWrite,
} from "@/models/entities/ticketing";
import { MockApiError } from "./http";
import { getModelsStore } from "./models-store";
import { getStore } from "./store";
import { getTradeStore } from "./trade-store";
import { landingAsset, publicAsset } from "@/lib/public-asset";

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
  verified: false,
});

const HOSTS = {
  zainab: person(
    "atelier.zainab",
    "Atelier Zainab",
    landingAsset("/landing/gele-portrait.w480.webp"),
    true,
  ),
  ade: person(
    "house.ade",
    "House of Adé",
    publicAsset("/demo/outfit-w17.jpg"),
    true,
  ),
  kola: person(
    "kola.studio",
    "Kola Studio",
    publicAsset("/demo/outfit-w10.jpg"),
    true,
  ),
};

const GUESTS: AccountRef[] = [
  person(
    "chidi.okafor",
    "Chidi Okafor",
    publicAsset("/reels/avatar-chinedu.ok.jpg"),
  ),
  person(
    "nneka.obi",
    "Nneka Obi",
    landingAsset("/landing/designer-red-gele.w480.webp"),
    true,
  ),
  person(
    "tunde.bello",
    "Tunde Bello",
    publicAsset("/reels/avatar-iyabo.asooke.jpg"),
  ),
  person(
    "amaka.eze",
    "Amaka Eze",
    publicAsset("/reels/avatar-atelier.ifeoma.jpg"),
  ),
  person(
    "zainab.musa",
    "Zainab Musa",
    landingAsset("/landing/gele-portrait.w480.webp"),
    true,
  ),
  person(
    "folake.adeyemi",
    "Folake Adeyemi",
    landingAsset("/landing/market-iro-buba.w480.webp"),
  ),
  person(
    "emeka.eze",
    "Emeka Eze",
    publicAsset("/reels/avatar-aisha.garba.atelier.jpg"),
  ),
  person(
    "ife.adewale",
    "Ife Adewale",
    publicAsset("/reels/avatar-kemi.asoebi.jpg"),
    true,
  ),
];

/** Said Interested, so they list under that tab. */
const INTERESTED: AccountRef[] = [
  person(
    "kemi.alabi",
    "Kemi Alabi",
    landingAsset("/landing/market-iro-buba.w480.webp"),
  ),
  person("seun.ojo", "Seun Ojo", publicAsset("/reels/avatar-chinedu.ok.jpg")),
  person(
    "ada.nwosu",
    "Ada Nwosu",
    publicAsset("/reels/avatar-atelier.ifeoma.jpg"),
  ),
  person(
    "bola.taiwo",
    "Bola Taiwo",
    landingAsset("/landing/gele-portrait.w480.webp"),
  ),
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
  suit: landingAsset("/landing/look-ankara-suit.w960.webp"),
  agbada: publicAsset("/demo/outfit-w17.jpg"),
  show: landingAsset("/landing/fashion-weeks/lagos-fashion-week.webp"),
  walk: landingAsset("/landing/look-red-carpet.w960.webp"),
  gele: landingAsset("/landing/designer-red-gele.w960.webp"),
  couple: landingAsset("/landing/couple-agbada.w960.webp"),
  nigeria: landingAsset("/landing/fashion-weeks/nigeria-fashion-week.webp"),
  edo: landingAsset("/landing/fashion-weeks/edo-carnival.webp"),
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
    /** The host hid the published replay from viewers. */
    hidden?: boolean;
  };
  cut: boolean;
  key_issued: boolean;
}

interface StoredEvent {
  event: EventItem & { host: AccountRef };
  rsvps: Map<string, RsvpState>;
  guests: Attendee[];
  followed_by: Set<string>;
}

interface StoredOrder {
  id: string;
  event_id: string;
  tier_id: string;
  buyer: string;
  quantity: number;
  amount_minor: number;
  currency: string;
  status: TicketOrder["status"];
  reference: string;
  tickets: IssuedTicket[];
}

interface StoredInvite {
  id: string;
  event_id: string;
  invitee: string;
  invited_by: string;
  message: string;
  state: InviteState;
  created_at: string;
  responded_at: string | null;
}

/** Most tickets one checkout takes. */
export const MAX_TICKETS_PER_ORDER = 6;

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

/** The strip of a week's page (R55): the API sends only the filled slots, in order. */
const WEEK_PICTURES: Record<string, FashionWeekPicture[] | undefined> = {
  "africa-fashion-week-nigeria": [
    { kind: "runway", url: COVER.show },
    { kind: "front_row", url: COVER.nigeria },
    { kind: "pit", url: COVER.edo },
    {
      kind: "backstage",
      url: landingAsset("/landing/fashion-weeks/accra-fashion-week.webp"),
    },
  ],
  "accra-fashion-week": [
    {
      kind: "runway",
      url: landingAsset("/landing/fashion-weeks/accra-fashion-week.webp"),
    },
    { kind: "backstage", url: COVER.show },
  ],
};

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
      cover_url: landingAsset("/landing/fashion-weeks/accra-fashion-week.webp"),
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
  /** Account ids the host muted, by stream. */
  private muted = new Map<string, Set<string>>();
  private followed = new Map<string, Set<string>>();
  private tiers: TicketTier[] = [];
  private orders: StoredOrder[] = [];
  private invites: StoredInvite[] = [];
  private checkouts = new Map<string, TicketCheckout>();

  constructor(readonly now: () => number = () => Date.now()) {
    const at = this.now();
    this.streams = seedStreams(at);
    this.events = seedEvents(at);
    this.weeks = seedWeeks(at);
    this.followed.set(
      "kiki.adeyemi",
      new Set([HOSTS.zainab.username, HOSTS.ade.username]),
    );
    this.seedOrganiserData(at);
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
      verified: getStore().designerByUsername(username)?.verified ?? false,
    };
  }

  /** Designers and organisers aged 18 and over host streams and events (D72, D73, R31). */
  private host(username: string, what: "live" | "events"): AccountRef {
    const account = getStore().accountByUsername(username);
    const organiser = getModelsStore().hasRole(username, "organiser");
    if (account.age_band === "13_17") {
      throw new MockApiError("forbidden", "Hosting is for adults", 403, {
        reason: "minor",
        for: what,
      });
    }
    if (!account.designer.enabled && !organiser) {
      throw new MockApiError(
        "forbidden",
        what === "live"
          ? "Live is for designers and organisers"
          : "Events are for organiser and designer accounts",
        403,
        {
          reason: what === "live" ? "host_required" : "organiser_required",
          for: what,
        },
      );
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
          !s.replay.hidden &&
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
      items: JSON.parse(JSON.stringify(s.comments.slice(-limit))).map(
        (c: LiveComment) => ({ pinned: false, ...c }),
      ),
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
    if (this.muted.get(id)?.has(this.ref(viewer).id)) {
      throw new MockApiError("muted", "The host muted you in this live", 403);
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

  private hostOnly(viewer: string, id: string): StoredStream {
    const s = this.find(id);
    if (viewer !== s.stream.host.username) {
      throw new MockApiError("not_found", "Live not found", 404);
    }
    if (s.stream.status !== "live") {
      throw new MockApiError("live_ended", "This live has ended", 410);
    }
    return s;
  }

  hideComment(viewer: string, id: string, commentId: string) {
    const s = this.hostOnly(viewer, id);
    if (!s.comments.some((c) => c.id === commentId)) {
      throw new MockApiError("not_found", "Comment not found", 404);
    }
    s.comments = s.comments.filter((c) => c.id !== commentId);
  }

  /** The viewer can't post here again and the comments they wrote are hidden. */
  muteViewer(viewer: string, id: string, accountId: string) {
    const s = this.hostOnly(viewer, id);
    if (accountId === s.stream.host.id) {
      throw new MockApiError(
        "validation_failed",
        "You can't mute yourself",
        422,
      );
    }
    this.muted.set(id, (this.muted.get(id) ?? new Set()).add(accountId));
    s.comments = s.comments.filter((c) => c.author.id !== accountId);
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
      replay: {
        state: s.replay.state,
        post_id: s.replay.post_id,
        hidden: s.replay.hidden === true,
      },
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

  private ownReplay(viewer: string, postId: string): StoredStream {
    const s = this.streams.find(
      (x) => x.replay.post_id === postId && x.replay.state === "published",
    );
    if (!s || s.stream.host.username !== viewer) {
      throw new MockApiError("not_found", "Not found", 404);
    }
    return s;
  }

  /** PUT /posts/{id}/hidden: true when the id is a live replay of this host. */
  setReplayHidden(viewer: string, postId: string, hidden: boolean) {
    this.ownReplay(viewer, postId).replay.hidden = hidden;
    return { post_id: postId, hidden };
  }

  /** DELETE /posts/{id} on a replay: the recording stays, so it can be posted again. */
  deleteReplay(viewer: string, postId: string) {
    const s = this.ownReplay(viewer, postId);
    s.replay = { state: "ready", post_id: null, asked_at: null };
  }

  isReplayPost(postId: string): boolean {
    return this.streams.some((s) => s.replay.post_id === postId);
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
    const copy = JSON.parse(JSON.stringify(e.event)) as StoredEvent["event"];
    const mine = e.rsvps.get(viewer);
    const live = this.streams.find(
      (s) => s.stream.event_id === e.event.id && s.stream.status === "live",
    );
    const replayOf = this.streams.find(
      (s) =>
        s.stream.event_id === e.event.id &&
        s.replay.state === "published" &&
        (!s.replay.hidden || s.stream.host.username === viewer),
    );
    const invite = this.invites.find(
      (i) =>
        i.event_id === e.event.id &&
        i.invitee === viewer &&
        i.state !== "withdrawn",
    );
    const isHost = copy.host.username === viewer;
    return {
      ...copy,
      guest_list_visible: copy.guest_list_visible === true,
      can_see_guest_list:
        isHost || (copy.guest_list_visible === true && mine !== undefined),
      is_host: isHost,
      press_kit_published: getTradeStore().eventKitPublished(e.event.id),
      host_followed: this.follows(viewer, copy.host.username),
      my_rsvp: mine ? { state: mine, remind: true } : undefined,
      live: live
        ? {
            stream_id: live.stream.id,
            status: "live",
            started_at: live.stream.started_at,
            viewers: live.stream.viewers,
          }
        : replayOf
          ? {
              stream_id: replayOf.stream.id,
              status: "ended",
              replay_post_id: replayOf.replay.post_id,
            }
          : undefined,
      ticketing: this.ticketing(e.event.id),
      lineup: this.invites
        .filter((i) => i.event_id === e.event.id && i.state === "accepted")
        .map((i) => this.ref(i.invitee)),
      my_invite: invite ? { id: invite.id, state: invite.state } : null,
    };
  }

  listEvents(
    viewer: string,
    q: {
      city?: string | null;
      week?: string | null;
      from?: string | null;
      to?: string | null;
      mine?: boolean;
    },
    cursor: string | null,
    limit: number,
  ): Page<EventItem> {
    let rows = this.events.map((e) => e.event);
    if (q.mine) {
      rows = rows.filter((e) => e.host.username === viewer);
    } else {
      rows = rows
        .filter((e) => e.status === "published")
        .filter((e) => Date.parse(e.ends_at) >= this.now())
        .filter((e) => !this.hidden(viewer, e.host.username))
        .filter((e) => getStore().discoverableBy(viewer, e.host.username));
    }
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

  /** The contract's rules for a write: a name, a future start, an end after it, and a place. */
  private checkEventWrite(body: {
    title?: string;
    starts_at?: string;
    ends_at?: string;
    online?: boolean;
    venue?: EventWrite["venue"];
  }) {
    const title = (body.title ?? "").trim();
    if (!title || title.length > 120) {
      throw new MockApiError("validation_failed", "Add an event name", 422, {
        field: "title",
      });
    }
    const starts = Date.parse(body.starts_at ?? "");
    const ends = Date.parse(body.ends_at ?? "");
    if (!Number.isFinite(starts) || !Number.isFinite(ends)) {
      throw new MockApiError("validation_failed", "Pick a time", 422, {
        field: "starts_at",
      });
    }
    if (starts < this.now() || ends < this.now()) {
      throw new MockApiError(
        "event_in_past",
        "Pick a time in the future",
        422,
        { field: "starts_at" },
      );
    }
    if (ends <= starts) {
      throw new MockApiError(
        "validation_failed",
        "The end must be after the start",
        422,
        { field: "ends_at" },
      );
    }
    return title;
  }

  /** POST /events: a draft the host publishes with a PATCH. */
  createEvent(viewer: string, body: EventWrite): EventItem {
    const me = this.host(viewer, "events");
    const title = this.checkEventWrite(body);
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
        status: "draft",
        going_count: 0,
        interested_count: 0,
        share_url: `/e/${id}`,
        is_host: true,
        host_followed: false,
        guest_list_visible: body.guest_list_visible === true,
      },
      rsvps: new Map(),
      guests: [],
      followed_by: new Set(),
    };
    this.events.push(stored);
    return this.eventView(viewer, stored);
  }

  /** PATCH /events/{id}: edits and the one-way status moves (draft, published, cancelled). */
  patchEvent(
    viewer: string,
    id: string,
    patch: Partial<EventWrite> & { status?: EventStatus },
  ): EventItem {
    const e = this.findEvent(id);
    if (e.event.host.username !== viewer) {
      throw new MockApiError("forbidden", "Not your event", 403);
    }
    const was = e.event.status;
    if (patch.status && patch.status !== was) {
      const allowed =
        (was === "draft" && patch.status === "published") ||
        (was !== "cancelled" && patch.status === "cancelled");
      if (!allowed) {
        throw new MockApiError(
          "invalid_transition",
          `A ${was} event can't become ${patch.status}`,
          409,
        );
      }
    }
    const editing = ["title", "starts_at", "ends_at", "venue", "online"].some(
      (k) => k in patch,
    );
    if (editing) {
      if (was === "cancelled") {
        throw new MockApiError(
          "event_cancelled",
          "This event was cancelled",
          409,
        );
      }
      const next = { ...e.event, ...patch };
      const ends = Date.parse(next.ends_at);
      if (
        (patch.title !== undefined && !patch.title.trim()) ||
        !(Date.parse(next.starts_at) < ends)
      ) {
        throw new MockApiError("validation_failed", "Check the event", 422, {
          field: patch.title !== undefined ? "title" : "ends_at",
        });
      }
      if (
        ("starts_at" in patch || "ends_at" in patch) &&
        (Date.parse(next.starts_at) < this.now() || ends < this.now())
      ) {
        throw new MockApiError(
          "event_in_past",
          "Pick a time in the future",
          422,
          { field: "starts_at" },
        );
      }
    }
    if (patch.title !== undefined) e.event.title = patch.title.trim();
    if (patch.description !== undefined) {
      e.event.description = patch.description;
    }
    if (patch.starts_at) e.event.starts_at = patch.starts_at;
    if (patch.ends_at) e.event.ends_at = patch.ends_at;
    if (patch.timezone) e.event.timezone = patch.timezone;
    if ("venue" in patch) e.event.venue = patch.venue ?? undefined;
    if (patch.online !== undefined) e.event.online = patch.online;
    if (patch.kind) e.event.kind = patch.kind;
    if (patch.guest_list_visible !== undefined) {
      e.event.guest_list_visible = patch.guest_list_visible;
    }
    if ("fashion_week" in patch) {
      const week = this.weeks.find((w) => w.slug === patch.fashion_week);
      e.event.fashion_week = week
        ? { id: week.id, slug: week.slug, name: week.name }
        : undefined;
    }
    if (patch.status) e.event.status = patch.status;
    return this.eventView(viewer, e);
  }

  /** DELETE /events/{id}: a draft only. */
  deleteEvent(viewer: string, id: string): void {
    const e = this.findEvent(id);
    if (e.event.host.username !== viewer) {
      throw new MockApiError("forbidden", "Not your event", 403);
    }
    if (e.event.status !== "draft") {
      throw new MockApiError(
        "event_not_draft",
        "Only a draft can be deleted",
        409,
      );
    }
    this.events = this.events.filter((x) => x !== e);
    this.tiers = this.tiers.filter((t) => t.event_id !== id);
    this.invites = this.invites.filter((i) => i.event_id !== id);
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
    const isHost = e.event.host.username === viewer;
    if (
      !isHost &&
      !(e.event.guest_list_visible === true && e.rsvps.has(viewer))
    ) {
      throw new MockApiError("not_found", "Event not found", 404);
    }
    // A guest reads names and avatars only: no city and no follow state.
    const items = e.guests
      .filter((g) => g.state === state)
      .map((g) =>
        isHost
          ? {
              ...g,
              followed: g.followed || this.follows(viewer, g.account.username),
            }
          : { account: g.account, state: g.state, created_at: g.created_at },
      );
    return { items: JSON.parse(JSON.stringify(items)), next_cursor: null };
  }

  // -- tickets --------------------------------------------------------------

  private tierView(t: TicketTier): TicketTier {
    return { ...t, remaining: Math.max(0, t.quantity - t.sold) };
  }

  private ticketing(eventId: string): EventItem["ticketing"] {
    const tiers = this.tiers.filter((t) => t.event_id === eventId);
    if (tiers.length === 0) return null;
    const open = tiers.filter((t) => t.quantity - t.sold > 0);
    const cheapest = [...(open.length > 0 ? open : tiers)].sort(
      (a, b) => a.price_minor - b.price_minor,
    )[0]!;
    return {
      from_minor: cheapest.price_minor,
      currency: cheapest.currency,
      sold_out: open.length === 0,
      has_tiers: true,
    };
  }

  private ownEvent(viewer: string, id: string): StoredEvent {
    const e = this.findEvent(id);
    if (e.event.host.username !== viewer) {
      throw new MockApiError("forbidden", "Not your event", 403);
    }
    return e;
  }

  /** The public tier list of a published event, or the host's own at any status. */
  ticketTiers(viewer: string, eventId: string): { items: TicketTier[] } {
    const e = this.findEvent(eventId);
    if (
      (e.event.status !== "published" && e.event.host.username !== viewer) ||
      this.hidden(viewer, e.event.host.username)
    ) {
      throw new MockApiError("not_found", "Event not found", 404);
    }
    return {
      items: this.tiers
        .filter((t) => t.event_id === eventId)
        .map((t) => this.tierView(t)),
    };
  }

  private checkTier(body: Partial<TicketTierWrite>, creating: boolean) {
    if (creating || body.name !== undefined) {
      const name = (body.name ?? "").trim();
      if (!name || name.length > 60) {
        throw new MockApiError("validation_failed", "Name the tier", 422, {
          field: "name",
        });
      }
    }
    if (creating || body.price_minor !== undefined) {
      const price = body.price_minor;
      if (price === undefined || !Number.isInteger(price) || price < 0) {
        throw new MockApiError("validation_failed", "Check the price", 422, {
          field: "price_minor",
        });
      }
    }
    if (creating && !/^[A-Za-z]{3}$/.test(body.currency ?? "")) {
      throw new MockApiError("validation_failed", "Choose a currency", 422, {
        field: "currency",
      });
    }
    if (creating || body.quantity !== undefined) {
      const qty = body.quantity;
      if (qty === undefined || !Number.isInteger(qty) || qty < 1) {
        throw new MockApiError("validation_failed", "Check the quantity", 422, {
          field: "quantity",
        });
      }
    }
  }

  addTier(viewer: string, eventId: string, body: TicketTierWrite): TicketTier {
    const e = this.ownEvent(viewer, eventId);
    if (e.event.status === "cancelled") {
      throw new MockApiError(
        "event_cancelled",
        "This event was cancelled",
        409,
      );
    }
    this.checkTier(body, true);
    const tier: TicketTier = {
      id: `tier-${(this.counter += 1)}`,
      event_id: eventId,
      name: body.name.trim(),
      price_minor: body.price_minor,
      currency: body.currency.toUpperCase(),
      quantity: body.quantity,
      sold: 0,
      remaining: body.quantity,
    };
    this.tiers.push(tier);
    return this.tierView(tier);
  }

  private findTier(id: string): TicketTier {
    const tier = this.tiers.find((t) => t.id === id);
    if (!tier) throw new MockApiError("not_found", "Tier not found", 404);
    return tier;
  }

  updateTier(
    viewer: string,
    tierId: string,
    patch: Partial<TicketTierWrite>,
  ): TicketTier {
    const tier = this.findTier(tierId);
    this.ownEvent(viewer, tier.event_id);
    this.checkTier(patch, false);
    if (patch.quantity !== undefined && patch.quantity < tier.sold) {
      throw new MockApiError(
        "tier_oversold",
        "The quantity can't go under what sold",
        409,
      );
    }
    if (
      tier.sold > 0 &&
      ((patch.price_minor !== undefined &&
        patch.price_minor !== tier.price_minor) ||
        (patch.currency !== undefined &&
          patch.currency.toUpperCase() !== tier.currency))
    ) {
      throw new MockApiError(
        "tier_sold",
        "The price is fixed once a ticket sold",
        409,
      );
    }
    if (patch.name !== undefined) tier.name = patch.name.trim();
    if (patch.price_minor !== undefined) tier.price_minor = patch.price_minor;
    if (patch.currency !== undefined) {
      tier.currency = patch.currency.toUpperCase();
    }
    if (patch.quantity !== undefined) tier.quantity = patch.quantity;
    return this.tierView(tier);
  }

  removeTier(viewer: string, tierId: string): void {
    const tier = this.findTier(tierId);
    this.ownEvent(viewer, tier.event_id);
    if (tier.sold > 0) {
      throw new MockApiError(
        "tier_sold",
        "A tier with sales can't be removed",
        409,
      );
    }
    this.tiers = this.tiers.filter((t) => t !== tier);
  }

  private orderView(o: StoredOrder): TicketOrder {
    return {
      id: o.id,
      status: o.status,
      quantity: o.quantity,
      amount_minor: o.amount_minor,
      currency: o.currency,
      reference: o.reference,
      tier: this.tierView(this.findTier(o.tier_id)),
    };
  }

  private issue(o: StoredOrder) {
    o.status = "paid";
    o.tickets = Array.from({ length: o.quantity }, () => ({
      id: `tkt-${(this.counter += 1)}`,
      code: `APR-${(this.counter * 7919).toString(36).toUpperCase().padStart(6, "0").slice(-6)}`,
    }));
  }

  /** A free tier confirms at once; a paid one waits for verify-payment. Oversell is refused. */
  checkout(
    viewer: string,
    eventId: string,
    body: { tier_id: string; quantity: number },
    key?: string | null,
  ): TicketCheckout {
    const memo = key ? this.checkouts.get(`${viewer}:${key}`) : undefined;
    if (memo) return JSON.parse(JSON.stringify(memo)) as TicketCheckout;
    const e = this.findEvent(eventId);
    if (
      e.event.status !== "published" ||
      this.hidden(viewer, e.event.host.username)
    ) {
      throw new MockApiError("not_found", "Event not found", 404);
    }
    if (Date.parse(e.event.ends_at) < this.now()) {
      throw new MockApiError("event_ended", "This event has ended", 409);
    }
    const tier = this.tiers.find(
      (t) => t.id === body.tier_id && t.event_id === eventId,
    );
    if (!tier) throw new MockApiError("not_found", "Tier not found", 404);
    const qty = body.quantity;
    if (!Number.isInteger(qty) || qty < 1 || qty > MAX_TICKETS_PER_ORDER) {
      throw new MockApiError(
        "validation_failed",
        `Choose 1 to ${MAX_TICKETS_PER_ORDER} tickets`,
        422,
        { field: "quantity" },
      );
    }
    if (tier.sold + qty > tier.quantity) {
      throw new MockApiError("sold_out", "Not enough tickets left", 409, {
        remaining: Math.max(0, tier.quantity - tier.sold),
      });
    }
    tier.sold += qty;
    const order: StoredOrder = {
      id: `ord-${(this.counter += 1)}`,
      event_id: eventId,
      tier_id: tier.id,
      buyer: viewer,
      quantity: qty,
      amount_minor: tier.price_minor * qty,
      currency: tier.currency,
      status: "pending",
      reference: `tkt_test_${this.counter.toString(36)}`,
      tickets: [],
    };
    const free = tier.price_minor === 0;
    if (free) this.issue(order);
    this.orders.push(order);
    const out: TicketCheckout = {
      order: this.orderView(order),
      checkout: {
        provider: free ? "free" : "paystack",
        url: null,
      },
    };
    if (key) {
      this.checkouts.set(`${viewer}:${key}`, JSON.parse(JSON.stringify(out)));
    }
    return out;
  }

  /** Settles a pending test order (the emulated hosted checkout always succeeds). */
  verifyPayment(
    viewer: string,
    orderId: string,
  ): { order: TicketOrder; tickets: IssuedTicket[] } {
    const order = this.orders.find((o) => o.id === orderId);
    if (!order || order.buyer !== viewer) {
      throw new MockApiError("not_found", "Order not found", 404);
    }
    if (order.status === "pending") this.issue(order);
    return {
      order: this.orderView(order),
      tickets: JSON.parse(JSON.stringify(order.tickets)),
    };
  }

  myTickets(viewer: string): Page<MyTicket> {
    const items: MyTicket[] = [];
    for (const o of this.orders) {
      if (o.buyer !== viewer || o.status !== "paid") continue;
      const e = this.findEvent(o.event_id).event;
      for (const ticket of o.tickets) {
        items.push({
          ticket,
          order: this.orderView(o),
          event: {
            id: e.id,
            title: e.title,
            starts_at: e.starts_at,
            ends_at: e.ends_at,
            timezone: e.timezone,
            cover_url: e.cover_url,
            venue: e.venue,
            online: e.online,
            host: e.host,
          },
        });
      }
    }
    items.sort((a, b) => a.event.starts_at.localeCompare(b.event.starts_at));
    return { items: JSON.parse(JSON.stringify(items)), next_cursor: null };
  }

  sales(viewer: string, eventId: string): EventSales {
    this.ownEvent(viewer, eventId);
    const tiers = this.tiers.filter((t) => t.event_id === eventId);
    const paid = this.orders.filter(
      (o) => o.event_id === eventId && o.status === "paid",
    );
    const by_tier = tiers.map((t) => {
      const rows = paid.filter((o) => o.tier_id === t.id);
      return {
        tier: this.tierView(t),
        sold: rows.reduce((n, o) => n + o.quantity, 0),
        gross_minor: rows.reduce((n, o) => n + o.amount_minor, 0),
      };
    });
    return {
      sold: by_tier.reduce((n, t) => n + t.sold, 0),
      gross_minor: by_tier.reduce((n, t) => n + t.gross_minor, 0),
      currency: tiers[0]?.currency ?? "",
      by_tier,
    };
  }

  // -- designer invites -----------------------------------------------------

  private inviteView(i: StoredInvite): EventInvite {
    return {
      id: i.id,
      event_id: i.event_id,
      state: i.state,
      message: i.message,
      invitee: this.ref(i.invitee),
      created_at: i.created_at,
      responded_at: i.responded_at,
    };
  }

  /** The host invites a designer: not blocked, not hidden, no repeat while one is open. */
  invite(
    viewer: string,
    eventId: string,
    body: { username?: string; message?: string },
  ): EventInvite {
    const e = this.ownEvent(viewer, eventId);
    if (e.event.status === "cancelled") {
      throw new MockApiError(
        "event_cancelled",
        "This event was cancelled",
        409,
      );
    }
    const username = (body.username ?? "").trim().replace(/^@/, "");
    if (!username) {
      throw new MockApiError("validation_failed", "Pick a designer", 422, {
        field: "username",
      });
    }
    const store = getStore();
    let invitee;
    try {
      invitee = store.accountByUsername(username);
    } catch {
      throw new MockApiError("not_found", "Designer not found", 404);
    }
    if (
      !invitee.designer.enabled ||
      invitee.username === viewer ||
      this.hidden(viewer, username) ||
      !store.discoverableBy(viewer, username)
    ) {
      throw new MockApiError("not_found", "Designer not found", 404);
    }
    const message = (body.message ?? "").trim();
    if (message.length > 300) {
      throw new MockApiError(
        "validation_failed",
        "At most 300 characters",
        422,
        {
          field: "message",
        },
      );
    }
    const open = this.invites.find(
      (i) =>
        i.event_id === eventId &&
        i.invitee === username &&
        (i.state === "pending" || i.state === "accepted"),
    );
    if (open) {
      throw new MockApiError(
        "already_invited",
        "This designer already has an invite",
        409,
      );
    }
    // The unique (event, invitee) row is reused when an earlier invite ended.
    const previous = this.invites.find(
      (i) => i.event_id === eventId && i.invitee === username,
    );
    const stored: StoredInvite = previous ?? {
      id: `inv-${(this.counter += 1)}`,
      event_id: eventId,
      invitee: username,
      invited_by: viewer,
      message,
      state: "pending",
      created_at: iso(this.now()),
      responded_at: null,
    };
    stored.message = message;
    stored.state = "pending";
    stored.responded_at = null;
    stored.created_at = iso(this.now());
    if (!previous) this.invites.push(stored);
    return this.inviteView(stored);
  }

  eventInvites(viewer: string, eventId: string): Page<EventInvite> {
    this.ownEvent(viewer, eventId);
    const items = this.invites
      .filter((i) => i.event_id === eventId)
      .map((i) => this.inviteView(i));
    return { items, next_cursor: null };
  }

  private findInvite(id: string): StoredInvite {
    const found = this.invites.find((i) => i.id === id);
    if (!found) throw new MockApiError("not_found", "Invite not found", 404);
    return found;
  }

  withdrawInvite(viewer: string, id: string): void {
    const invite = this.findInvite(id);
    this.ownEvent(viewer, invite.event_id);
    if (invite.state !== "pending") {
      throw new MockApiError("invite_closed", "This invite was answered", 409);
    }
    invite.state = "withdrawn";
    invite.responded_at = iso(this.now());
  }

  myInvites(viewer: string, state?: string | null): Page<MyEventInvite> {
    const items = this.invites
      .filter(
        (i): i is StoredInvite & { state: MyEventInvite["state"] } =>
          i.invitee === viewer &&
          i.state !== "withdrawn" &&
          (!state || i.state === state),
      )
      .filter((i) => this.findEvent(i.event_id).event.status !== "draft")
      .map((i) => this.myInviteView(i));
    return { items, next_cursor: null };
  }

  private myInviteView(
    i: StoredInvite & { state: MyEventInvite["state"] },
  ): MyEventInvite {
    const e = this.findEvent(i.event_id).event;
    return {
      id: i.id,
      state: i.state,
      message: i.message,
      event: {
        id: e.id,
        title: e.title,
        starts_at: e.starts_at,
        ends_at: e.ends_at,
        timezone: e.timezone,
        cover_url: e.cover_url,
        host: e.host,
      },
      created_at: i.created_at,
    };
  }

  /** Only the invited designer answers, and only a pending invite. */
  respondInvite(
    viewer: string,
    id: string,
    answer: "accepted" | "declined",
  ): EventInvite {
    const invite = this.findInvite(id);
    if (invite.invitee !== viewer) {
      throw new MockApiError("not_found", "Invite not found", 404);
    }
    if (invite.state !== "pending") {
      throw new MockApiError("invite_closed", "This invite was answered", 409);
    }
    invite.state = answer;
    invite.responded_at = iso(this.now());
    // The API answers with the invite as the host reads it (service.RespondInvite: *model.EventInvite).
    return this.inviteView(invite);
  }

  // -- seeds for the organiser flows ----------------------------------------

  /** An event Amara hosts (a draft, one on sale with a line-up, one that ended), and tiers on a seeded event. */
  private seedOrganiserData(now: number) {
    const at = (days: number, hour: number) => {
      const d = new Date(now + days * DAY);
      d.setUTCHours(hour, 0, 0, 0);
      return d.getTime();
    };
    const host = this.ref("amara.designs");
    const own = (
      id: string,
      title: string,
      startMs: number,
      status: EventStatus,
      cover: string,
    ) =>
      this.events.push({
        event: {
          id,
          kind: "runway_show",
          title,
          description:
            "A small evening of made-to-measure looks, with fittings and a runway walk.",
          cover_url: cover,
          starts_at: iso(startMs),
          ends_at: iso(startMs + 3 * HOUR),
          timezone: "Africa/Lagos",
          venue: venue("Amara Studio", "Lagos", "Nigeria"),
          online: false,
          host,
          status,
          going_count: 0,
          interested_count: 0,
          share_url: `/e/${id}`,
          is_host: false,
          host_followed: false,
          guest_list_visible: true,
        },
        rsvps: new Map(),
        guests: [],
        followed_by: new Set(),
      });
    own(
      "evt-amara-evening",
      "Studio Evening",
      at(5, 17),
      "published",
      COVER.gele,
    );
    own(
      "evt-amara-capsule",
      "Spring Capsule Preview",
      at(20, 16),
      "draft",
      COVER.couple,
    );
    own(
      "evt-amara-trunk",
      "Autumn Trunk Show",
      at(-10, 15),
      "published",
      COVER.walk,
    );
    const tier = (
      id: string,
      eventId: string,
      name: string,
      price_minor: number,
      quantity: number,
      sold: number,
    ) =>
      this.tiers.push({
        id,
        event_id: eventId,
        name,
        price_minor,
        currency: "GBP",
        quantity,
        sold,
        remaining: quantity - sold,
      });
    tier(
      "tier-night-general",
      "evt-ankara-night-market",
      "General",
      1500,
      200,
      128,
    );
    tier(
      "tier-night-vip",
      "evt-ankara-night-market",
      "Front Row",
      4500,
      30,
      29,
    );
    tier(
      "tier-night-community",
      "evt-ankara-night-market",
      "Community Pass",
      0,
      50,
      0,
    );
    tier("tier-evening-general", "evt-amara-evening", "General", 1200, 60, 12);
    this.invites.push(
      {
        id: "inv-seed-tunde",
        event_id: "evt-amara-evening",
        invitee: "tunde.o",
        invited_by: "amara.designs",
        message: "Would you show three looks at the evening?",
        state: "pending",
        created_at: iso(now - 2 * HOUR),
        responded_at: null,
      },
      {
        id: "inv-seed-eniola",
        event_id: "evt-amara-evening",
        invitee: "eniola.stitches",
        invited_by: "amara.designs",
        message: "",
        state: "accepted",
        created_at: iso(now - DAY),
        responded_at: iso(now - 20 * HOUR),
      },
    );
  }

  // -- fashion weeks --------------------------------------------------------

  /** The week's runways and events, so its counts always match its page. */
  private weekShows(slug: string) {
    return {
      events: this.events.filter(
        (e) =>
          e.event.fashion_week?.slug === slug && e.event.status === "published",
      ),
      runways: this.streams.filter(
        (s) => s.week === slug && s.stream.status === "scheduled",
      ),
    };
  }

  fashionWeeks(): FashionWeek[] {
    return this.weeks.map((week) => {
      const { events, runways } = this.weekShows(week.slug);
      return {
        // The listing page the week was read from; the API always sends it.
        source_url: `https://apparule.example/fashion-weeks/${week.slug}`,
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
      source_url: `https://apparule.example/fashion-weeks/${week.slug}`,
      ...JSON.parse(JSON.stringify(week)),
      runway_count: runways.length,
      event_count: events.length,
      pictures: WEEK_PICTURES[slug],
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
