// Mock stories, tray, viewers and sponsored slot (api.md §2.6, D67, D77).
// State lives on MockStore (`stories`, `storyViews`, `reposts`); these are
// pure functions over it so store.ts only carries the fields.
import type {
  Post,
  Story,
  StoryAccount,
  StoryLook,
  StoryMedia,
  StoryTrayItem,
  StoryViewer,
  StoryViewerPage,
} from "@/models";
import { MockApiError } from "./http";
import type { MockStore } from "./store";
import { uuid } from "@/lib/uuid";

const HOUR = 60 * 60 * 1000;

/** A stored story: the API's Story is read from it (`storyView`), with the look resolved at read time as the API does. */
export interface StoryRow {
  id: string;
  author: string;
  kind: Story["kind"];
  media: StoryMedia;
  audience: Story["audience"];
  text_overlay: string | null;
  look_post_id: string | null;
  created_at: string;
  expires_at: string;
  deleted?: boolean;
}

export interface ViewRow {
  story_id: string;
  username: string;
  viewed_at: string;
  reaction: StoryViewer["reaction"];
  replied: boolean;
}

/** Account of the one designer the seed has "live" now (the LIVE ring). */
export const LIVE_USERNAME = "maisonbisi";

function hoursAgo(hours: number): string {
  return new Date(Date.now() - hours * HOUR).toISOString();
}

function story(
  id: string,
  author: string,
  file: string,
  text: string | null,
  lookPostId: string | null,
  createdHoursAgo: number,
): StoryRow {
  return {
    id,
    author,
    kind: "photo",
    media: { url: `/demo/${file}`, width: 1080, height: 1920 },
    audience: "followers",
    text_overlay: text,
    look_post_id: lookPostId,
    created_at: hoursAgo(createdHoursAgo),
    expires_at: hoursAgo(createdHoursAgo - 24),
  };
}

export function seedStories(): StoryRow[] {
  return [
    story(
      "story-amara-1",
      "amara.designs",
      "outfit-w01.jpg",
      "Ankara maxi skirt, cut to your measure.",
      "post-ankara-gown",
      5,
    ),
    story(
      "story-amara-2",
      "amara.designs",
      "outfit-w16.jpg",
      "Matching prints for two.",
      "post-print-couple",
      3,
    ),
    story(
      "story-amara-3",
      "amara.designs",
      "outfit-w14.jpg",
      "New fabrics on the table today.",
      null,
      2,
    ),
    story(
      "story-bisi-1",
      "maisonbisi",
      "outfit-w13.jpg",
      "Little senator, ready in three weeks.",
      "post-asooke-set",
      4,
    ),
    story("story-bisi-2", "maisonbisi", "outfit-w00.jpg", null, null, 1),
    story(
      "story-tunde-1",
      "tunde.o",
      "outfit-w17.jpg",
      "New grey agbada, ready in five days.",
      "post-agbada",
      7,
    ),
    story(
      "story-eniola-1",
      "eniola.stitches",
      "outfit-w18.jpg",
      "Cutting for the September calendar.",
      null,
      30,
    ),
  ];
}

/** Viewers of amara.designs' stories (the own-story frames). */
export function seedViews(): ViewRow[] {
  const rows: [string, string, number, ViewRow["reaction"], boolean][] = [
    ["story-amara-1", "ada.eze", 2, "love", false],
    ["story-amara-1", "maisonbisi", 2, null, false],
    ["story-amara-1", "kiki.adeyemi", 3, "love", true],
    ["story-amara-1", "tola.mak", 5, null, false],
    ["story-amara-1", "chidi.n", 6, "love", false],
    ["story-amara-2", "funmi.b", 1, null, false],
    ["story-amara-2", "ada.eze", 2, "love", false],
  ];
  return rows.map(([story_id, username, h, reaction, replied]) => ({
    story_id,
    username,
    viewed_at: hoursAgo(h),
    reaction,
    replied,
  }));
}

/** The API's AccountRef of an account. */
function accountOf(
  store: MockStore,
  username: string,
): StoryAccount & { id: string; is_designer: boolean; verified: boolean } {
  const account = store.accountByUsername(username);
  const designer = store.designerByUsername(username);
  const post = store.posts.find((p) => p.designer.username === username);
  return {
    id: account.id,
    username,
    display_name: account.display_name,
    avatar_url:
      account.avatar_url ?? designer?.avatar_url ?? post?.media[0]?.url ?? null,
    is_designer: Boolean(designer),
    verified: designer?.verified ?? false,
  };
}

/** The tagged look as the API reads it from the post: caption, price in its currency, designer. */
function storyLook(store: MockStore, postId: string | null): StoryLook | null {
  if (!postId) return null;
  const post = store.posts.find((p) => p.id === postId);
  if (!post) return null;
  return {
    post_id: post.id,
    caption: post.caption,
    ...(post.base_price_cents !== null
      ? {
          price: {
            amount_minor: post.base_price_cents,
            currency: post.currency,
          },
        }
      : {}),
    designer: accountOf(store, post.designer.username),
  };
}

/** One stored story as the API answers it to `viewerUsername`. */
export function storyView(
  store: MockStore,
  row: StoryRow,
  viewerUsername: string,
): Story {
  const viewer = store.accountByUsername(viewerUsername);
  const own = row.author === viewerUsername;
  const look = storyLook(store, row.look_post_id);
  return {
    id: row.id,
    author: accountOf(store, row.author),
    kind: row.kind,
    media: row.media,
    audience: row.audience,
    text_overlay: row.text_overlay,
    ...(look ? { look } : {}),
    seen: own || store.storySeen.has(`${viewer.id}:${row.id}`),
    ...(own
      ? {
          view_count: store.storyViews.filter((v) => v.story_id === row.id)
            .length,
        }
      : {}),
    created_at: row.created_at,
    expires_at: row.expires_at,
  };
}

function visible(row: StoryRow): boolean {
  return new Date(row.expires_at).getTime() > Date.now() && !row.deleted;
}

export function storyTray(
  store: MockStore,
  viewerUsername: string,
): StoryTrayItem[] {
  const viewer = store.accountByUsername(viewerUsername);
  const mine = store.stories.filter(
    (s) => s.author === viewerUsername && visible(s),
  );
  // Own ring first, only while the caller has an unexpired story (api.md §2.6).
  const items: StoryTrayItem[] =
    mine.length > 0
      ? [
          {
            account: accountOf(store, viewerUsername),
            unseen: false,
            latest_at: mine[mine.length - 1]!.created_at,
            has_live: false,
            own: true,
          },
        ]
      : [];
  const authors = [
    ...new Set(
      store.stories
        .filter((s) => s.author !== viewerUsername && visible(s))
        .map((s) => s.author),
    ),
  ]
    .filter((a) => store.follows.has(`${viewer.id}:${a}`))
    .filter((a) => !store.blockedEither(viewerUsername, a));
  const rows = authors.map((author) => {
    const own = store.stories.filter((s) => s.author === author && visible(s));
    const unseen = own.some(
      (s) => !store.storySeen.has(`${viewer.id}:${s.id}`),
    );
    return {
      account: accountOf(store, author),
      unseen,
      latest_at: own[own.length - 1]!.created_at,
      has_live: author === LIVE_USERNAME && store.liveNow,
    } satisfies StoryTrayItem;
  });
  rows.sort(
    (a, b) =>
      Number(b.has_live) - Number(a.has_live) ||
      Number(b.unseen) - Number(a.unseen) ||
      b.latest_at.localeCompare(a.latest_at),
  );
  const groups = [...items, ...rows];
  const ad = storyAdGroup(store, viewerUsername);
  if (!ad) return groups;
  // D77: a sponsored group follows every 5th group; a shorter tray ends with it.
  const at = groups.length >= 5 ? 5 : groups.length;
  return [...groups.slice(0, at), ad, ...groups.slice(at)];
}

/** Serves the viewer has hidden: a hidden ad is never served again. */
const hiddenStoryAds = new WeakMap<MockStore, Set<string>>();

export function hideStoryAd(store: MockStore, serveId: string): void {
  const hidden = hiddenStoryAds.get(store) ?? new Set<string>();
  hidden.add(serveId);
  hiddenStoryAds.set(store, hidden);
}

/** The sponsored story group (D77): none for a minor, a hidden ad or a blocked pair. */
function storyAdGroup(
  store: MockStore,
  viewerUsername: string,
): StoryTrayItem | null {
  const postId = sponsoredPostId(store, viewerUsername);
  const post = store.posts.find((p) => p.id === postId);
  const media = post?.media[0]?.url;
  if (!post || !media) return null;
  const serveId = `serve-story-${post.id}`;
  if (hiddenStoryAds.get(store)?.has(serveId)) return null;
  const advertiser = accountOf(store, post.designer.username);
  return {
    account: advertiser,
    unseen: true,
    latest_at: new Date().toISOString(),
    has_live: false,
    sponsored: {
      serve_id: serveId,
      label: "Sponsored",
      advertiser,
      cta: "view_look",
      expires_at: new Date(Date.now() + 24 * HOUR).toISOString(),
      kind: "promoted_post",
      post_id: post.id,
      media_url: media,
      headline: post.caption || undefined,
    },
  };
}

export function accountStories(
  store: MockStore,
  username: string,
  viewerUsername: string,
): Story[] {
  const viewer = store.accountByUsername(viewerUsername);
  const rows = store.stories.filter((s) => s.author === username && visible(s));
  if (rows.length === 0) {
    throw new MockApiError("not_found", "Story not found", 404);
  }
  if (
    username !== viewerUsername &&
    !store.follows.has(`${viewer.id}:${username}`)
  ) {
    throw new MockApiError("not_found", "Story not found", 404);
  }
  return rows.map((row) => storyView(store, row, viewerUsername));
}

export const STORIES_PER_DAY = 30;

/** The quick reactions the API takes on a story (service/stories_reply.go). */
export const STORY_REACTIONS: ViewRow["reaction"][] = [
  "love",
  "fire",
  "clap",
  "laugh",
  "wow",
  "sad",
];

/** POST /stories (api.md §2.6): one story from an uploaded item. */
export function createStory(
  store: MockStore,
  username: string,
  input: {
    media_id?: string;
    audience?: string;
    text_overlay?: string;
    look_post_id?: string;
  },
): StoryRow {
  const account = store.accountByUsername(username);
  if (!input.media_id) {
    throw new MockApiError("validation_failed", "media_id is required", 422);
  }
  const audience = input.audience === "everyone" ? "everyone" : "followers";
  const text = input.text_overlay?.trim() ?? "";
  if (text.length > 80) {
    throw new MockApiError(
      "validation_failed",
      "A story caption is at most 80 characters",
      422,
    );
  }
  if (
    audience === "everyone" &&
    (!account.designer.enabled || account.age_band === "13_17")
  ) {
    throw new MockApiError("forbidden", "Only followers can see this", 403, {
      reason: account.designer.enabled ? "age_band" : "designer_required",
    });
  }
  const dayAgo = Date.now() - 24 * HOUR;
  const recent = store.stories.filter(
    (s) => s.author === username && new Date(s.created_at).getTime() > dayAgo,
  );
  if (recent.length >= STORIES_PER_DAY) {
    throw new MockApiError(
      "rate_limited",
      `You've reached today's limit of ${STORIES_PER_DAY} stories`,
      429,
    );
  }
  const media = store.getMedia(input.media_id);
  if (input.look_post_id) {
    const post = store.posts.find(
      (p) => p.id === input.look_post_id && p.designer.username === username,
    );
    if (!post) {
      throw new MockApiError("not_found", "Look not found", 404);
    }
  }
  const now = new Date().toISOString();
  const video = media.contentType.startsWith("video/");
  const row: StoryRow = {
    id: `story-${uuid()}`,
    author: username,
    kind: video ? "video" : "photo",
    media: {
      url: `/api/mock/v1/media/${input.media_id}`,
      width: 1080,
      height: 1920,
      ...(video ? { duration_ms: 15_000 } : {}),
    },
    audience,
    text_overlay: text || null,
    look_post_id: input.look_post_id ?? null,
    created_at: now,
    expires_at: new Date(Date.now() + 24 * HOUR).toISOString(),
  };
  store.stories.push(row);
  return row;
}

export function markSeen(
  store: MockStore,
  viewerUsername: string,
  ids: string[],
): void {
  const viewer = store.accountByUsername(viewerUsername);
  for (const id of ids) {
    const row = store.stories.find((s) => s.id === id);
    if (!row || row.author === viewerUsername) continue;
    const key = `${viewer.id}:${id}`;
    if (store.storySeen.has(key)) continue;
    store.storySeen.add(key);
    store.storyViews.push({
      story_id: id,
      username: viewerUsername,
      viewed_at: new Date().toISOString(),
      reaction: null,
      replied: false,
    });
  }
}

export function storyViewers(
  store: MockStore,
  storyId: string,
  viewerUsername: string,
): StoryViewerPage {
  const row = store.stories.find((s) => s.id === storyId);
  if (!row || row.author !== viewerUsername || !visible(row)) {
    throw new MockApiError("not_found", "Story not found", 404);
  }
  const views = store.storyViews
    .filter((v) => v.story_id === storyId)
    .sort((a, b) => b.viewed_at.localeCompare(a.viewed_at));
  const items: StoryViewer[] = views.map((v) => ({
    account: accountOf(store, v.username),
    viewed_at: v.viewed_at,
    reaction: v.reaction,
    replied: v.replied,
  }));
  return { items, next_cursor: null };
}

export function deleteStory(
  store: MockStore,
  storyId: string,
  viewerUsername: string,
): void {
  const row = store.stories.find((s) => s.id === storyId);
  if (!row || row.author !== viewerUsername || !visible(row)) {
    throw new MockApiError("not_found", "Story not found", 404);
  }
  row.deleted = true;
}

export function replyToStory(
  store: MockStore,
  storyId: string,
  viewerUsername: string,
  input: { body?: string; reaction?: string },
): void {
  const row = store.stories.find((s) => s.id === storyId);
  if (!row || !visible(row)) {
    throw new MockApiError("story_expired", "This story has ended", 410);
  }
  if (!input.body?.trim() && !input.reaction) {
    throw new MockApiError("validation_failed", "Say something first", 422);
  }
  const reaction = input.reaction as ViewRow["reaction"] | undefined;
  if (reaction !== undefined && !STORY_REACTIONS.includes(reaction!)) {
    // The API refuses any other name (service/stories_reply.go).
    throw new MockApiError(
      "validation_failed",
      "reaction must be love, fire, clap, laugh, wow or sad",
      422,
    );
  }
  markSeen(store, viewerUsername, [storyId]);
  const view = store.storyViews.find(
    (v) => v.story_id === storyId && v.username === viewerUsername,
  );
  if (view) {
    if (reaction) view.reaction = reaction;
    if (input.body?.trim()) view.replied = true;
  }
}

/** The sponsored slot (D77): one serve for a designer the viewer does not follow. */
export function sponsoredPostId(
  store: MockStore,
  viewerUsername: string,
): string | null {
  const viewer = store.accountByUsername(viewerUsername);
  const candidate = store.posts.find(
    (p) =>
      p.designer.username !== viewerUsername &&
      !store.follows.has(`${viewer.id}:${p.designer.username}`) &&
      // A blocked pair is never served the other's ad (flows/ads.md §6).
      !store.blockedEither(viewerUsername, p.designer.username),
  );
  return candidate?.id ?? null;
}

/** The keys model.FeedItem adds to model.Post: a plain Post answer never has them. */
const FEED_ONLY = [
  "kind",
  "duration_ms",
  "view_count",
  "repost_count",
  "reposted",
  "reposted_by",
  "playback",
  "sponsored",
] as const;

/** A post as a plain model.Post answer (explore, saved, a profile's posts). */
export function asPost(post: Post): Post {
  const out = { ...post } as Record<string, unknown>;
  for (const key of FEED_ONLY) delete out[key];
  return out as unknown as Post;
}

/** A post as a feed card (model.FeedItem): the post plus its kind and views, always sent. */
export function asFeedItem(
  post: Post,
): Post & { kind: string; view_count: number } {
  const p = post as Post & { view_count?: number };
  return {
    ...p,
    kind: p.kind ?? "image",
    view_count: p.view_count ?? 0,
    repost_count: p.repost_count ?? 0,
    reposted: p.reposted ?? false,
  };
}

export function withSponsored(post: Post): Post {
  return {
    ...post,
    sponsored: {
      serve_id: `serve-${post.id}`,
      label: "Sponsored",
      advertiser: {
        id: post.designer.id,
        username: post.designer.username,
        display_name: post.designer.display_name,
        avatar_url: post.designer.avatar_url,
        is_designer: true,
        verified: post.designer.verified,
      },
      cta: "Request this outfit",
      expires_at: new Date(Date.now() + 24 * HOUR).toISOString(),
    },
  };
}
