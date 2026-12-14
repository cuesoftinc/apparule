"use client";

// Public-profile controller (B6): profile header (designer or regular
// user), the Looks grid, the Reels, Reposts and Tagged tabs (each loaded on
// its own so a failed tab shows its own error under a header that already
// drew), the follow morph (MI-7, optimistic) and the followers/following
// lists of the dialog.
import { shopRepo } from "@/models/repositories/shop-repo";
import { useCallback, useEffect, useMemo, useState } from "react";
import type {
  Post,
  ProfileTab,
  ProfileTileData,
  PublicProfile,
  Reel,
  UserSummary,
} from "@/models";
import { ApiError, type Page } from "@/lib/api";
import {
  engagementStore,
  followStore,
  seedEngagement,
  seedFollows,
  type FollowFields,
  setFollow,
  useStoreItems,
  withEngagement,
  withFollow,
} from "@/lib/optimistic";
import { postsRepo } from "@/models/repositories/posts-repo";
import { profilesRepo } from "@/models/repositories/profiles-repo";
import { useOnBlockChange } from "./block-events";
import {
  useOnPostDeleted,
  useOnPostDeleteSettled,
  useOnPostRestored,
} from "./post-events";
import { useMorePages, type MorePagesView } from "./use-more-pages";
import { usePagedList } from "./use-paged-list";

export type ProfileLoadError = "not_found" | "failed";

/** A post as a tile: its first picture, a carousel mark for several. */
export function postTile(post: Post, reposted = false): ProfileTileData {
  const first = post.media[0];
  return {
    id: post.id,
    kind: "post",
    src: first?.url ?? null,
    variants: first?.variants,
    alt: first?.alt_text ?? post.caption,
    carousel: post.media.length > 1,
    likeCount: post.like_count,
    commentCount: post.comment_count,
    reposted: reposted || undefined,
  };
}

/** A Reel as a tile: its poster and the view count chip. */
export function reelTile(reel: Reel, reposted = false): ProfileTileData {
  return {
    id: reel.id,
    kind: "reel",
    src: reel.playback.poster_url ?? null,
    alt: reel.caption ?? "Reel",
    views: reel.view_count,
    likeCount: reel.like_count,
    commentCount: reel.comment_count,
    reposted: reposted || undefined,
  };
}

function isReel(item: Reel | Post): item is Reel {
  return "playback" in item;
}

function seedProfile(profile: PublicProfile) {
  if (profile.kind !== "designer") return;
  seedFollows([
    {
      username: profile.designer.username,
      viewer_follows: profile.viewer_follows,
      followers_count: profile.designer.followers_count,
    },
  ]);
}

/** The header with the local follow state and follower count laid over it. */
function withFollowedProfile(
  profile: PublicProfile,
  items: ReadonlyMap<string, FollowFields>,
): PublicProfile {
  if (profile.kind !== "designer") return profile;
  const local = withFollow(
    {
      username: profile.designer.username,
      viewer_follows: profile.viewer_follows,
      followers_count: profile.designer.followers_count,
    },
    items,
  );
  return {
    ...profile,
    viewer_follows: local.viewer_follows ?? profile.viewer_follows,
    designer: {
      ...profile.designer,
      followers_count:
        local.followers_count ?? profile.designer.followers_count,
    },
  };
}

function withNewPosts(held: Post[], items: Post[]): Post[] {
  const ids = new Set(held.map((p) => p.id));
  return [...held, ...items.filter((p) => !ids.has(p.id))];
}

export function usePublicProfile(username: string, expectSelf = false) {
  const [fetched, setProfile] = useState<PublicProfile | null>(null);
  const [storedPosts, setPosts] = useState<Post[]>([]);
  const [storedSaved, setSaved] = useState<Post[]>([]);
  const engagement = useStoreItems(engagementStore);
  const followed = useStoreItems(followStore);
  const profile = useMemo(
    () => (fetched ? withFollowedProfile(fetched, followed) : null),
    [fetched, followed],
  );
  const posts = useMemo(
    () => storedPosts.map((p) => withEngagement(p, engagement)),
    [storedPosts, engagement],
  );
  const saved = useMemo(
    () => storedSaved.map((p) => withEngagement(p, engagement)),
    [storedSaved, engagement],
  );
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<ProfileLoadError | null>(null);
  const [looksFailed, setLooksFailed] = useState(false);
  const [attempt, setAttempt] = useState(0);
  // The Looks and the saved grid read their next pages as the end scrolls in.
  const looksMore = useMorePages<Post>(
    (cursor) => profilesRepo.posts(username, cursor),
    (items) => {
      seedEngagement(items);
      setPosts((prev) => withNewPosts(prev, items));
    },
  );
  const savedMore = useMorePages<Post>(
    (cursor) => profilesRepo.saved(cursor),
    (items) => {
      seedEngagement(items);
      setSaved((prev) => withNewPosts(prev, items));
    },
  );
  const { start: startLooks } = looksMore;
  const { start: startSaved } = savedMore;

  // Views mount one instance per username (page keys by the route param) —
  // loading starts true; state settles only in promise callbacks. The Looks
  // and the saved grid are asked for with the header, not after it.
  useEffect(() => {
    let cancelled = false;
    const looks = profilesRepo.posts(username);
    const savedLooks = expectSelf ? profilesRepo.saved() : null;
    looks.catch(() => undefined);
    savedLooks?.catch(() => undefined);
    profilesRepo.get(username).then(
      async (loaded) => {
        if (cancelled) return;
        seedProfile(loaded);
        setProfile(loaded);
        setError(null);
        try {
          const [page, savedPage] = await Promise.all([
            loaded.kind === "designer" ? looks : null,
            loaded.viewer_is_self ? (savedLooks ?? profilesRepo.saved()) : null,
          ]);
          if (cancelled) return;
          if (page) {
            seedEngagement(page.items);
            setPosts(page.items);
            startLooks(page.next_cursor);
          }
          if (savedPage) {
            seedEngagement(savedPage.items);
            setSaved(savedPage.items);
            startSaved(savedPage.next_cursor);
          }
        } catch {
          // the header drew; the Looks tab shows its own error
          if (!cancelled) setLooksFailed(true);
        } finally {
          if (!cancelled) setLoading(false);
        }
      },
      (e: unknown) => {
        if (cancelled) return;
        setError(
          e instanceof ApiError && e.status === 404 ? "not_found" : "failed",
        );
        setLoading(false);
      },
    );
    return () => {
      cancelled = true;
    };
  }, [username, attempt, expectSelf, startLooks, startSaved]);

  /** Try Again on a failed profile load. */
  const retry = useCallback(() => {
    setLoading(true);
    setError(null);
    setLooksFailed(false);
    setAttempt((n) => n + 1);
  }, []);

  // The post-block step: a blocked profile reads as unavailable.
  useOnBlockChange(() => setAttempt((n) => n + 1));

  // A deleted look leaves the grids and the post count of the header.
  useOnPostDeleted((postId) => {
    setPosts((prev) => prev.filter((p) => p.id !== postId));
    setSaved((prev) => prev.filter((p) => p.id !== postId));
  });

  // A delete that failed: the grids and counts read again.
  useOnPostRestored(() => setAttempt((n) => n + 1));

  /** Re-read the header counts without a loading state (after a list follow). */
  const refresh = useCallback(async () => {
    try {
      const next = await profilesRepo.get(username);
      seedProfile(next);
      setProfile(next);
    } catch {
      // keep the drawn header; the next load converges it
    }
  }, [username]);

  useOnPostDeleteSettled(() => void refresh());

  /** Optimistic follow/unfollow with follower-count tick (MI-7 + MI-18). */
  const toggleFollow = useCallback(async () => {
    if (!profile || profile.kind !== "designer") return;
    await setFollow(
      username,
      {
        viewer_follows: profile.viewer_follows,
        followers_count: profile.designer.followers_count,
      },
      !profile.viewer_follows,
      (on) => (on ? postsRepo.follow(username) : postsRepo.unfollow(username)),
      () => new Error("follow_failed"),
    );
  }, [profile, username]);

  /**
   * Re-sync one grid tile from the server when the post modal closes —
   * modal like/save/comment mutations live in the modal's own usePost
   * (PR #103 review; same seam as useFeed.syncPost). Saved membership can
   * flip in the modal, so the self-only saved grid takes the post in or out.
   */
  const syncPost = useCallback(
    async (id: string) => {
      try {
        const fresh = await postsRepo.get(id);
        seedEngagement([fresh]);
        setPosts((prev) => prev.map((p) => (p.id === id ? fresh : p)));
        if (profile?.viewer_is_self) {
          setSaved((prev) =>
            fresh.saved
              ? prev.some((p) => p.id === id)
                ? prev.map((p) => (p.id === id ? fresh : p))
                : [fresh, ...prev]
              : prev.filter((p) => p.id !== id),
          );
        }
      } catch {
        // keep the rendered tiles; the next load converges them
      }
    },
    [profile],
  );

  return {
    profile,
    posts,
    saved,
    loading,
    error,
    looksFailed,
    retry,
    refresh,
    toggleFollow,
    syncPost,
    looksMore,
    savedMore,
  };
}

export type ProfileTilesState =
  | { status: "loading" }
  | { status: "error" }
  | { status: "ready"; tiles: ProfileTileData[] };

function tilesOf(
  page: Page<Reel | Post>,
  map: (item: Reel | Post) => ProfileTileData[],
): Page<ProfileTileData> {
  return { items: page.items.flatMap(map), next_cursor: page.next_cursor };
}

function readTiles(
  username: string,
  tab: ProfileTab,
  cursor: string | undefined,
): Promise<Page<ProfileTileData>> {
  function from<T>(read: (name: string, at?: string) => Promise<Page<T>>) {
    return cursor ? read(username, cursor) : read(username);
  }
  if (tab === "reels") {
    return from(profilesRepo.reels).then((page) =>
      tilesOf(page, (reel) => [reelTile(reel as Reel)]),
    );
  }
  if (tab === "reposts") {
    return from(profilesRepo.reposts).then((page) =>
      tilesOf(page, (item) => [
        isReel(item) ? reelTile(item, true) : postTile(item, true),
      ]),
    );
  }
  if (tab === "shop") {
    return shopRepo.get(username).then((shop) => ({
      items: shop.items.map((item): ProfileTileData => ({
        id: item.id,
        kind: "post",
        src: item.image_url,
        alt: item.name,
        href: item.url,
      })),
      next_cursor: null,
    }));
  }
  return from(profilesRepo.tagged).then((page) =>
    tilesOf(page, (item) => (isReel(item) ? [] : [postTile(item)])),
  );
}

/**
 * The Reels, Reposts, Tagged and Shop tabs, paged as the end scrolls in.
 * Tagged lists the looks the account is tagged in; like the phone app it
 * keeps the posts, not Reels.
 */
export function useProfileTiles(
  username: string,
  tab: ProfileTab,
  enabled: boolean,
): { state: ProfileTilesState; retry: () => void; more: MorePagesView } {
  const list = usePagedList<ProfileTileData>({
    key: `${username}:${tab}`,
    enabled: enabled && tab !== "looks",
    idOf: (tile) => `${tile.kind}-${tile.id}`,
    fetchPage: (cursor) => readTiles(username, tab, cursor),
  });
  const { reload, setItems } = list;
  // A block or unblock re-reads the tab: the server drops the blocked pair's
  // Reels and reposted looks.
  useOnBlockChange(reload);
  useOnPostDeleted((postId) =>
    setItems((tiles) => tiles.filter((t) => t.id !== postId)),
  );
  useOnPostRestored(reload);

  const state: ProfileTilesState = list.loading
    ? { status: "loading" }
    : list.error
      ? { status: "error" }
      : { status: "ready", tiles: list.items };
  return { state, retry: reload, more: list };
}

/** Followers/following lists of the dialog, fetched when it opens and paged as the end scrolls in. */
export function useFollowList(
  username: string,
  kind: "followers" | "following",
  open: boolean,
) {
  const list = usePagedList<UserSummary>({
    key: `${kind}:${username}`,
    enabled: open,
    idOf: (row) => row.username,
    fetchPage: (cursor) => {
      const read =
        kind === "followers" ? profilesRepo.followers : profilesRepo.following;
      return cursor ? read(username, cursor) : read(username);
    },
  });
  const followed = useStoreItems(followStore);
  const { items } = list;
  useEffect(() => {
    seedFollows(items);
  }, [items]);
  const shownRows = useMemo(
    () => items.map((r) => withFollow(r, followed)),
    [items, followed],
  );

  /** Optimistic MI-7 morph on a row. */
  const toggleFollow = useCallback(
    (row: UserSummary) =>
      setFollow(
        row.username,
        { viewer_follows: row.viewer_follows },
        !row.viewer_follows,
        (on) =>
          on
            ? postsRepo.follow(row.username)
            : postsRepo.unfollow(row.username),
        () => new Error("follow_failed"),
      ),
    [],
  );

  return {
    rows: shownRows,
    loading: open && list.loading,
    failed: list.error,
    retry: list.reload,
    toggleFollow,
    more: list,
  };
}

/** Whether a designer has a Cueprise store connected (the Shop tab shows); only a designer is asked. */
export function useHasShop(username: string, designer: boolean): boolean {
  const [has, setHas] = useState(false);
  useEffect(() => {
    if (!designer) return;
    let cancelled = false;
    shopRepo.get(username).then(
      (shop) => {
        if (!cancelled) setHas(shop.connected);
      },
      () => {
        if (!cancelled) setHas(false);
      },
    );
    return () => {
      cancelled = true;
    };
  }, [username, designer]);
  return designer && has;
}
