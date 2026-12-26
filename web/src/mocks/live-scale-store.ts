// Live-at-scale mock — the TEST_MODE stand-in for the running order, ticketed
// access, room load and highlights (api: live scale routes). It reads the
// live store's streams and adds what the real API stores beside them.
import type {
  LiveAccess,
  LiveHighlight,
  LiveLoad,
  LiveLook,
  LiveStream,
} from "@/models/entities/live";
import { MockApiError } from "./http";
import { getLiveStore } from "./live-store";
import { getTradeStore } from "./trade-store";
import { landingAsset } from "@/lib/public-asset";

const KEY = Symbol.for("apparule.mock-live-scale-store");

interface Scale {
  access: LiveAccess;
  looks: LiveLook[];
  highlights: LiveHighlight[];
  /** Accounts that hold a ticket to the show. */
  tickets: Set<string>;
  /** Overrides the viewer count the load level reads. */
  viewers: number | null;
}

/** Where a room starts to degrade; the same numbers as the API's defaults. */
export const LOAD_STEPS = { busy: 5000, heavy: 25000, overflow: 100000 };

export function loadOf(viewers: number, slow: number): LiveLoad {
  const out: LiveLoad = {
    level: "normal",
    chat: "open",
    poll_comments_ms: 3000,
    reaction_batch_ms: 0,
    slow_mode_s: slow,
  };
  const floor = (n: number) => {
    out.slow_mode_s = Math.max(out.slow_mode_s, n);
  };
  if (viewers >= LOAD_STEPS.overflow) {
    Object.assign(out, {
      level: "overflow",
      chat: "closed",
      poll_comments_ms: 15000,
      reaction_batch_ms: 4000,
    });
    floor(30);
  } else if (viewers >= LOAD_STEPS.heavy) {
    Object.assign(out, {
      level: "heavy",
      chat: "followers",
      poll_comments_ms: 8000,
      reaction_batch_ms: 2000,
    });
    floor(20);
  } else if (viewers >= LOAD_STEPS.busy) {
    Object.assign(out, {
      level: "busy",
      poll_comments_ms: 5000,
      reaction_batch_ms: 1000,
    });
    floor(8);
  }
  return out;
}

const COVERS = [
  landingAsset("/landing/look-ankara-suit.w960.webp"),
  landingAsset("/landing/look-red-carpet.w960.webp"),
  landingAsset("/landing/couple-agbada.w960.webp"),
  landingAsset("/landing/designer-red-gele.w960.webp"),
];

function seedLooks(stream: LiveStream, now: number): LiveLook[] {
  const names: [string, number | null, string | null][] = [
    ["Ankara Suit", 8500, "GBP"],
    ["Red Carpet Gown", 24000, "GBP"],
    ["Agbada Set", 15000, "GBP"],
    ["Gele and Wrapper", null, null],
  ];
  return names.map(([caption, price, currency], i) => ({
    id: `${stream.id}-look-${i + 1}`,
    post_id: `post-${stream.id}-${i + 1}`,
    position: i,
    shown_at: i < 2 ? new Date(now - (2 - i) * 6 * 60_000).toISOString() : null,
    current: i === 1,
    caption,
    cover_url: COVERS[i],
    designer: stream.host,
    price_minor: price,
    currency,
    orderable: price !== null,
    try_on_ready: false,
  }));
}

export class LiveScaleStore {
  private rooms = new Map<string, Scale>();

  constructor(readonly now: () => number = () => Date.now()) {}

  private room(id: string): Scale {
    let r = this.rooms.get(id);
    if (!r) {
      const stream = getLiveStore().stream("kiki.adeyemi", id);
      r = {
        access: id === "live-ade-aso-oke" ? "ticketed" : "free",
        looks: stream.status === "live" ? seedLooks(stream, this.now()) : [],
        highlights: [],
        tickets: new Set(),
        viewers: null,
      };
      this.rooms.set(id, r);
    }
    return r;
  }

  /** What the stream response adds beside the live store's fields. */
  facts(id: string, stream: LiveStream) {
    const r = this.room(id);
    const current = r.looks.find((l) => l.current);
    return {
      access: r.access,
      playback_kind: "ll_hls" as const,
      auto_highlights: true,
      current_look_id: current?.id ?? null,
      load: loadOf(r.viewers ?? stream.viewers, stream.comments_slow_mode_s),
    };
  }

  /** A ticketed room admits the host and ticket holders; nobody else. */
  admit(viewer: string, stream: LiveStream) {
    const r = this.room(stream.id);
    const eventId = stream.event_id ?? "event-ade-aso-oke-night";
    if (
      r.access === "ticketed" &&
      viewer !== stream.host.username &&
      !r.tickets.has(viewer) &&
      !getTradeStore().pressAdmitted(viewer, eventId)
    ) {
      throw new MockApiError("forbidden", "This show needs a ticket", 403, {
        reason: "ticket_required",
        event_id: eventId,
      });
    }
  }

  grantTicket(viewer: string, id: string) {
    this.room(id).tickets.add(viewer);
  }

  setViewers(id: string, n: number | null) {
    this.room(id).viewers = n;
  }

  looks(viewer: string, id: string): LiveLook[] {
    const stream = getLiveStore().stream(viewer, id);
    this.admit(viewer, stream);
    return JSON.parse(JSON.stringify(this.room(id).looks));
  }

  showLook(viewer: string, id: string, lookId: string) {
    const stream = getLiveStore().stream(viewer, id);
    if (viewer !== stream.host.username) {
      throw new MockApiError("not_found", "Live not found", 404);
    }
    const r = this.room(id);
    const look = r.looks.find((l) => l.id === lookId);
    if (!look) throw new MockApiError("not_found", "Look not found", 404);
    for (const l of r.looks) l.current = l.id === lookId;
    look.shown_at ??= new Date(this.now()).toISOString();
  }

  /** The host's running order: these posts, in this order. */
  setLooks(viewer: string, id: string, postIds: string[]): LiveLook[] {
    const stream = getLiveStore().stream(viewer, id);
    if (viewer !== stream.host.username) {
      throw new MockApiError("not_found", "Live not found", 404);
    }
    if (postIds.length > 40 || new Set(postIds).size !== postIds.length) {
      throw new MockApiError(
        "validation_failed",
        "post_ids must be at most 40 distinct post ids",
        422,
      );
    }
    const r = this.room(id);
    const before = new Map(r.looks.map((l) => [l.post_id, l]));
    r.looks = postIds.map((postId, position) => ({
      ...(before.get(postId) ?? {
        id: `${id}-look-${postId}`,
        post_id: postId,
        shown_at: null,
        current: false,
        caption: postId,
        cover_url: null,
        designer: stream.host,
        price_minor: null,
        currency: null,
        orderable: false,
        try_on_ready: false,
      }),
      position,
    }));
    return JSON.parse(JSON.stringify(r.looks)) as LiveLook[];
  }

  setAccess(viewer: string, id: string, access: LiveAccess) {
    const stream = getLiveStore().stream(viewer, id);
    if (viewer !== stream.host.username) {
      throw new MockApiError("not_found", "Live not found", 404);
    }
    if (stream.status === "live") {
      throw new MockApiError(
        "live_in_progress",
        "Access can't change while the stream is live",
        409,
      );
    }
    this.room(id).access = access;
  }

  highlights(viewer: string, id: string): LiveHighlight[] {
    const stream = getLiveStore().stream(viewer, id);
    if (viewer !== stream.host.username) {
      throw new MockApiError("not_found", "Live not found", 404);
    }
    return JSON.parse(JSON.stringify(this.room(id).highlights));
  }

  clip(viewer: string, id: string, startS: number, endS: number, caption = "") {
    const stream = getLiveStore().stream(viewer, id);
    if (viewer !== stream.host.username) {
      throw new MockApiError("not_found", "Live not found", 404);
    }
    if (startS < 0 || endS - startS < 3 || endS - startS > 90) {
      throw new MockApiError(
        "validation_failed",
        "A highlight runs 3 to 90 seconds",
        422,
      );
    }
    const r = this.room(id);
    const made: LiveHighlight = {
      id: `${id}-hl-${r.highlights.length + 1}`,
      source: "host",
      start_s: startS,
      end_s: endS,
      caption,
      status: "requested",
      post_id: null,
      created_at: new Date(this.now()).toISOString(),
    };
    r.highlights.push(made);
    return JSON.parse(JSON.stringify(made)) as LiveHighlight;
  }

  /** The provider's clip arrives a moment after the ask. */
  settle(id: string) {
    for (const h of this.room(id).highlights) {
      if (h.status === "requested") h.status = "ready";
    }
  }

  postHighlight(viewer: string, id: string, hid: string): LiveHighlight {
    this.highlights(viewer, id);
    const h = this.room(id).highlights.find((x) => x.id === hid);
    if (!h) throw new MockApiError("not_found", "Highlight not found", 404);
    if (h.status === "requested") {
      throw new MockApiError(
        "highlight_not_ready",
        "The clip isn't ready yet",
        409,
      );
    }
    h.status = "posted";
    h.post_id ??= `reel-${h.id}`;
    return JSON.parse(JSON.stringify(h)) as LiveHighlight;
  }

  discard(viewer: string, id: string, hid: string) {
    this.highlights(viewer, id);
    const r = this.room(id);
    r.highlights = r.highlights.filter((x) => x.id !== hid);
  }
}

export function getLiveScale(): LiveScaleStore {
  const g = globalThis as unknown as Record<symbol, LiveScaleStore | undefined>;
  return (g[KEY] ??= new LiveScaleStore());
}

export function resetLiveScale(): LiveScaleStore {
  const g = globalThis as unknown as Record<symbol, LiveScaleStore | undefined>;
  return (g[KEY] = new LiveScaleStore());
}
