// Reels mock store — the TEST_MODE stand-in for api.md §2.7. Its own module
// singleton beside the main store: a Reel id starts with `reel-`, and the
// shared like, save, comment and follow routes hand those ids here.
import type {
  AccountRef,
  Reel,
  ReelComment,
  RepostResult,
} from "@/models/entities/reel";
import { MockApiError } from "./http";
import { uuid } from "@/lib/uuid";
import { landingAsset, publicAsset } from "@/lib/public-asset";

export const REEL_ID_PREFIX = "reel-";

export function isReelId(id: string): boolean {
  return id.startsWith(REEL_ID_PREFIX);
}

const hoursAgo = (h: number) =>
  new Date(Date.now() - h * 3_600_000).toISOString();

const DESIGNERS: Record<string, AccountRef> = {
  zainab: {
    id: "acc-reel-zainab",
    username: "atelier.zainab",
    display_name: "Atelier Zainab",
    avatar_url: publicAsset("/reels/avatar-atelier.ifeoma.jpg"),
    is_designer: true,
    verified: true,
    viewer_follows: false,
  },
  kola: {
    id: "acc-reel-kola",
    username: "kola.studio",
    display_name: "Kola Studio",
    avatar_url: publicAsset("/reels/avatar-iyabo.asooke.jpg"),
    is_designer: true,
    verified: true,
    viewer_follows: true,
  },
  amara: {
    id: "acc-amara",
    username: "amara.designs",
    display_name: "Amara Designs",
    avatar_url: publicAsset("/demo/outfit-w15.jpg"),
    is_designer: true,
    verified: false,
    viewer_follows: false,
  },
  nneka: {
    id: "acc-reel-nneka",
    username: "nneka.obi",
    display_name: "Nneka Obi",
    avatar_url: publicAsset("/reels/avatar-chinedu.ok.jpg"),
    is_designer: true,
    verified: false,
    viewer_follows: true,
  },
};

interface ReelSeed {
  id: string;
  designer: keyof typeof DESIGNERS;
  caption: string;
  poster: string;
  look_title?: string;
  price?: { amount_minor: number; currency: string };
  duration_ms: number;
  likes: number;
  comments: number;
  reposts: number;
  shares: number;
  views: number;
  hours: number;
  /** false = a profile Reels grid only, never in the For You or Following lists. */
  feed?: false;
}

const REEL_SEEDS: ReelSeed[] = [
  {
    id: "reel-ankara-suit",
    designer: "zainab",
    caption:
      "Walking the Ankara look from sketch to street, every seam cut to the client's own measurements.",
    poster: publicAsset("/reels/ytc-ankara-bomber.jpg"),
    look_title: "Ankara Suit",
    price: { amount_minor: 8500, currency: "GBP" },
    duration_ms: 24_000,
    likes: 3800,
    comments: 211,
    reposts: 96,
    shares: 471,
    views: 41200,
    hours: 3,
  },
  {
    id: "reel-agbada-fitting",
    designer: "kola",
    caption: "A cream agbada fitting in the studio, last pins before it ships.",
    poster: publicAsset("/reels/marchetti-agbada-suit.jpg"),
    look_title: "Cream Agbada",
    price: { amount_minor: 4500000, currency: "NGN" },
    duration_ms: 31_000,
    likes: 1240,
    comments: 48,
    reposts: 12,
    shares: 60,
    views: 9800,
    hours: 9,
  },
  {
    id: "reel-kaftan-street",
    designer: "nneka",
    caption: "Green kaftan with hand-stitched panels, shot in Yaba.",
    poster: landingAsset("/landing/look-kaftan.w960.webp"),
    price: { amount_minor: 12000, currency: "EUR" },
    duration_ms: 18_000,
    likes: 902,
    comments: 31,
    reposts: 7,
    shares: 22,
    views: 5400,
    hours: 20,
  },
  {
    id: "reel-two-piece",
    designer: "zainab",
    caption: "Royal blue agbada, made for a wedding guest in Lagos.",
    poster: publicAsset("/reels/iyabo-agbada-royal.jpg"),
    duration_ms: 27_000,
    likes: 410,
    comments: 9,
    reposts: 3,
    shares: 14,
    views: 2100,
    hours: 30,
  },
  {
    id: "reel-amara-ankara-wrap",
    designer: "amara",
    caption: "An ankara wrap dress, pinned and pressed in the studio.",
    poster: publicAsset("/demo/outfit-w01.jpg"),
    duration_ms: 21_000,
    likes: 640,
    comments: 22,
    reposts: 5,
    shares: 18,
    views: 12_400,
    hours: 40,
    feed: false,
  },
  {
    id: "reel-amara-street-fit",
    designer: "amara",
    caption: "Street fitting for a two piece set, shot in Surulere.",
    poster: publicAsset("/demo/outfit-w06.jpg"),
    duration_ms: 17_000,
    likes: 410,
    comments: 12,
    reposts: 2,
    shares: 9,
    views: 8100,
    hours: 52,
    feed: false,
  },
  {
    id: "reel-amara-sketch-to-cut",
    designer: "amara",
    caption: "From sketch to cut in sixty seconds.",
    poster: publicAsset("/demo/outfit-w10.jpg"),
    duration_ms: 60_000,
    likes: 980,
    comments: 40,
    reposts: 11,
    shares: 30,
    views: 21_000,
    hours: 70,
    feed: false,
  },
];

const COMMENT_AUTHORS = {
  tunde: { id: "acc-tunde-bello", username: "tunde.bello" },
  zainab: { id: "acc-reel-zainab", username: "atelier.zainab" },
  mira: { id: "acc-mira-okoye", username: "mira.okoye" },
};

function seedComments(): ReelComment[] {
  const base = {
    post_id: "reel-ankara-suit",
    hidden_by_moderation: false,
    liked: false,
  };
  return [
    {
      ...base,
      id: "rc-1",
      parent_id: null,
      author: {
        ...COMMENT_AUTHORS.tunde,
        avatar_url: publicAsset("/reels/avatar-kemi.asoebi.jpg"),
      },
      body: "That walk is everything. Does the suit come in sizes above 16?",
      like_count: 31,
      created_at: hoursAgo(2),
    },
    {
      ...base,
      id: "rc-2",
      parent_id: null,
      author: {
        ...COMMENT_AUTHORS.zainab,
        avatar_url: publicAsset("/reels/avatar-atelier.ifeoma.jpg"),
      },
      body: "@tunde Yes! Every suit is cut to your measurements, in any size.",
      like_count: 12,
      created_at: hoursAgo(2),
    },
    {
      ...base,
      id: "rc-3",
      parent_id: "rc-2",
      author: {
        ...COMMENT_AUTHORS.mira,
        avatar_url: publicAsset("/reels/avatar-aisha.garba.atelier.jpg"),
      },
      body: "The print on this suit is gorgeous, saving it for my sister’s wedding.",
      like_count: 5,
      created_at: hoursAgo(2),
    },
  ];
}

interface ReelState {
  reel: Reel;
  /** A new Reel is hidden until this time (the mock's transcode). */
  readyAt?: number;
}

const TRANSCODE_MS = 5_000;

class ReelsStore {
  private reels = new Map<string, ReelState>();
  private order: string[] = [];
  private comments: ReelComment[] = [];
  private seq = 100;
  private designerFollows = new Map<string, boolean>();

  constructor() {
    for (const s of REEL_SEEDS) {
      const designer = DESIGNERS[s.designer];
      const reel: Reel = {
        id: s.id,
        kind: "reel",
        designer: { ...designer },
        caption: s.caption,
        price: s.price,
        look_title: s.look_title,
        duration_ms: s.duration_ms,
        playback: { state: "ready", poster_url: s.poster },
        like_count: s.likes,
        comment_count: s.comments,
        repost_count: s.reposts,
        save_count: Math.round(s.likes / 8),
        share_count: s.shares,
        view_count: s.views,
        liked: false,
        saved: false,
        reposted: false,
        created_at: hoursAgo(s.hours),
      };
      this.reels.set(s.id, { reel });
      if (s.feed !== false) this.order.push(s.id);
      // Follows of a profile-only designer belong to the main store.
      if (s.feed !== false) {
        this.designerFollows.set(designer.username, !!designer.viewer_follows);
      }
    }
    this.comments = seedComments();
  }

  /** GET /posts/{id} of a Reel: the Reel's own shape, as the API answers it. */
  reel(id: string): Reel {
    return this.project(this.get(id));
  }

  /** One designer's Reels, newest first, whether or not the feeds list them. */
  profileReels(username: string): Reel[] {
    return [...this.reels.values()]
      .map((state) => this.project(state))
      .filter((reel) => reel.designer.username === username)
      .sort((a, b) => b.created_at.localeCompare(a.created_at));
  }

  /** The Reels the viewer reposted (the own Reposts tab). */
  repostedReels(): Reel[] {
    return [...this.reels.values()]
      .filter((state) => state.reel.reposted)
      .map((state) => this.project(state));
  }

  knowsDesigner(username: string): boolean {
    return this.designerFollows.has(username);
  }

  /** Reels this account posted in the last 24 hours (the daily limit). */
  countToday(username: string): number {
    const since = Date.now() - 24 * 3_600_000;
    return [...this.reels.values()].filter(
      ({ reel }) =>
        reel.designer.username === username &&
        new Date(reel.created_at).getTime() > since &&
        !REEL_SEEDS.some((seed) => seed.id === reel.id),
    ).length;
  }

  /** POST /posts with kind reel: the Reel lands first, still processing. */
  create(input: {
    designer: AccountRef;
    caption?: string;
    look_title?: string;
    price?: { amount_minor: number; currency: string };
    poster_url?: string;
    duration_ms: number;
  }): Reel {
    const id = `${REEL_ID_PREFIX}${uuid()}`;
    const reel: Reel = {
      id,
      kind: "reel",
      designer: { ...input.designer },
      caption: input.caption,
      price: input.price,
      look_title: input.look_title,
      duration_ms: input.duration_ms,
      playback: { state: "processing", poster_url: input.poster_url },
      like_count: 0,
      comment_count: 0,
      repost_count: 0,
      save_count: 0,
      share_count: 0,
      view_count: 0,
      liked: false,
      saved: false,
      reposted: false,
      created_at: new Date().toISOString(),
    };
    this.reels.set(id, { reel, readyAt: Date.now() + TRANSCODE_MS });
    this.order.unshift(id);
    this.designerFollows.set(input.designer.username, false);
    return reel;
  }

  setFollow(username: string, on: boolean): void {
    if (!this.designerFollows.has(username)) {
      throw new MockApiError("not_found", "Designer not found", 404);
    }
    this.designerFollows.set(username, on);
  }

  private project(state: ReelState): Reel {
    const { reel } = state;
    return {
      // What the API's Reel always sends (model.Reel, no omitempty).
      style_tags: [],
      try_on_ready: false,
      host_hidden: false,
      ...reel,
      designer: {
        ...reel.designer,
        viewer_follows: this.designerFollows.get(reel.designer.username),
      },
    };
  }

  private get(id: string): ReelState {
    const state = this.reels.get(id);
    if (!state) throw new MockApiError("not_found", "Reel not found", 404);
    if (state.readyAt !== undefined && Date.now() >= state.readyAt) {
      state.reel.playback = { ...state.reel.playback, state: "ready" };
      state.readyAt = undefined;
    }
    return state;
  }

  list(
    tab: "reels" | "following",
    cursor: string | null,
    limit: number,
    hidden: (designer: string) => boolean = () => false,
  ): { items: Reel[]; next_cursor: string | null } {
    const all = this.order
      .map((id) => this.project(this.get(id)))
      .filter((r) => r.playback.state === "ready")
      .filter((r) => !hidden(r.designer.username))
      .filter(
        (r) => tab === "reels" || this.designerFollows.get(r.designer.username),
      );
    const offset = cursor
      ? Number(Buffer.from(cursor, "base64url").toString("utf8")) || 0
      : 0;
    const items = all.slice(offset, offset + limit);
    const next = offset + limit;
    return {
      items,
      next_cursor:
        next < all.length
          ? Buffer.from(String(next), "utf8").toString("base64url")
          : null,
    };
  }

  setEngagement(id: string, kind: "like" | "save", on: boolean): void {
    const { reel } = this.get(id);
    if (kind === "like") {
      if (reel.liked !== on) reel.like_count += on ? 1 : -1;
      reel.liked = on;
    } else {
      if (reel.saved !== on) {
        reel.save_count = Math.max(0, (reel.save_count ?? 0) + (on ? 1 : -1));
      }
      reel.saved = on;
    }
  }

  setRepost(id: string, on: boolean): RepostResult {
    const { reel } = this.get(id);
    if (reel.reposted !== on) reel.repost_count += on ? 1 : -1;
    reel.reposted = on;
    return { reposted: reel.reposted, repost_count: reel.repost_count };
  }

  share(id: string): { share_count: number } {
    const { reel } = this.get(id);
    reel.share_count = (reel.share_count ?? 0) + 1;
    return { share_count: reel.share_count };
  }

  recordViews(views: { post_id: string; watched_ms: number }[]): void {
    for (const v of views) {
      const state = this.reels.get(v.post_id);
      if (state && v.watched_ms >= Math.min(3000, state.reel.duration_ms / 2)) {
        state.reel.view_count += 1;
      }
    }
  }

  commentsFor(id: string): ReelComment[] {
    this.get(id);
    return this.comments.filter((c) => c.post_id === id);
  }

  addComment(
    id: string,
    author: { id: string; username: string; avatar_url: string | null },
    body: string,
    parentId: string | null,
  ): ReelComment {
    const { reel } = this.get(id);
    const text = body.trim();
    if (!text || text.length > 500) {
      throw new MockApiError(
        "validation_failed",
        "A comment is 1 to 500 characters",
        422,
      );
    }
    const comment: ReelComment = {
      id: `rc-${++this.seq}`,
      post_id: id,
      parent_id: parentId,
      author,
      body: text,
      like_count: 0,
      liked: false,
      hidden_by_moderation: false,
      created_at: new Date().toISOString(),
    };
    this.comments.push(comment);
    reel.comment_count += 1;
    return comment;
  }

  setCommentLike(commentId: string, on: boolean): ReelComment {
    const comment = this.comments.find((c) => c.id === commentId);
    if (!comment) throw new MockApiError("not_found", "Comment not found", 404);
    if (comment.liked !== on) comment.like_count += on ? 1 : -1;
    comment.liked = on;
    return comment;
  }
}

const KEY = "__apparule_reels_store__";
type Holder = { [KEY]?: ReelsStore };

export function getReelsStore(): ReelsStore {
  const holder = globalThis as unknown as Holder;
  holder[KEY] ??= new ReelsStore();
  return holder[KEY];
}

export function resetReelsStore(): ReelsStore {
  const holder = globalThis as unknown as Holder;
  holder[KEY] = new ReelsStore();
  return holder[KEY];
}
