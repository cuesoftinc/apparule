// Mock stories, tray, viewers and sponsored slot (api.md §2.6, D67, D77).
// State lives on MockStore (`stories`, `storyViews`, `reposts`); these are
// pure functions over it so store.ts only carries the fields.
import type {
  Post,
  Story,
  StoryAccount,
  StoryTrayItem,
  StoryViewer,
  StoryViewers,
} from "@/models";
import { lookTitle } from "@/lib/look-title";
import { MockApiError } from "./http";
import type { MockStore } from "./store";
import { uuid } from "@/lib/uuid";

const HOUR = 60 * 60 * 1000;

export interface StoryRow extends Story {
  author: string;
  deleted?: boolean;
}

export interface ViewRow {
  story_id: string;
  username: string;
  viewed_at: string;
  reaction?: string;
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
  look: Story["look"],
  createdHoursAgo: number,
): StoryRow {
  return {
    id,
    author,
    media_url: `/demo/${file}`,
    media_kind: "photo",
    text_overlay: text,
    look,
    seen: false,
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
      {
        post_id: "post-ankara-gown",
        title: "Ankara Maxi Skirt",
        price_minor: 4_500_000,
        currency: "NGN",
      },
      5,
    ),
    story(
      "story-amara-2",
      "amara.designs",
      "outfit-w16.jpg",
      "Matching prints for two.",
      {
        post_id: "post-print-couple",
        title: "Print Couple Set",
        price_minor: null,
        currency: "NGN",
      },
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
      {
        post_id: "post-asooke-set",
        title: "Little Senator",
        price_minor: 6_200_000,
        currency: "NGN",
      },
      4,
    ),
    story("story-bisi-2", "maisonbisi", "outfit-w00.jpg", null, null, 1),
    story(
      "story-tunde-1",
      "tunde.o",
      "outfit-w17.jpg",
      "New grey agbada, ready in five days.",
      {
        post_id: "post-agbada",
        title: "Aso Oke Agbada",
        price_minor: 9_000_000,
        currency: "NGN",
      },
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
  const rows: [string, string, number, string | undefined, boolean][] = [
    ["story-amara-1", "ada.eze", 2, "heart", false],
    ["story-amara-1", "maisonbisi", 2, undefined, false],
    ["story-amara-1", "kiki.adeyemi", 3, "heart", true],
    ["story-amara-1", "tola.mak", 5, undefined, false],
    ["story-amara-1", "chidi.n", 6, "heart", false],
    ["story-amara-2", "funmi.b", 1, undefined, false],
    ["story-amara-2", "ada.eze", 2, "heart", false],
  ];
  return rows.map(([story_id, username, h, reaction, replied]) => ({
    story_id,
    username,
    viewed_at: hoursAgo(h),
    reaction,
    replied,
  }));
}

function accountOf(store: MockStore, username: string): StoryAccount {
  const account = store.accountByUsername(username);
  const designer = store.designerByUsername(username);
  const post = store.posts.find((p) => p.designer.username === username);
  return {
    username,
    display_name: account.display_name,
    avatar_url:
      account.avatar_url ?? designer?.avatar_url ?? post?.media[0]?.url ?? null,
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
  return rows.map((row) => ({
    id: row.id,
    media_url: row.media_url,
    media_kind: row.media_kind,
    text_overlay: row.text_overlay,
    look: row.look,
    created_at: row.created_at,
    expires_at: row.expires_at,
    seen:
      username === viewerUsername ||
      store.storySeen.has(`${viewer.id}:${row.id}`),
  }));
}

export const STORIES_PER_DAY = 30;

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
  let look: Story["look"] = null;
  if (input.look_post_id) {
    const post = store.posts.find(
      (p) => p.id === input.look_post_id && p.designer.username === username,
    );
    if (!post) {
      throw new MockApiError("not_found", "Look not found", 404);
    }
    look = {
      post_id: post.id,
      title: lookTitle(post.caption),
      price_minor: post.base_price_cents,
      currency: post.currency,
    };
  }
  const now = new Date().toISOString();
  const row: StoryRow = {
    id: `story-${uuid()}`,
    author: username,
    media_url: `/api/mock/v1/media/${input.media_id}`,
    media_kind: media.contentType.startsWith("video/") ? "video" : "photo",
    text_overlay: text || null,
    look,
    seen: false,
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
      replied: false,
    });
  }
}

export function storyViewers(
  store: MockStore,
  storyId: string,
  viewerUsername: string,
): StoryViewers {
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
  return {
    items,
    seen_count: items.length,
    reaction_count: items.filter((v) => v.reaction).length,
    next_cursor: null,
  };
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
  markSeen(store, viewerUsername, [storyId]);
  const view = store.storyViews.find(
    (v) => v.story_id === storyId && v.username === viewerUsername,
  );
  if (view) {
    if (input.reaction) view.reaction = input.reaction;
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
