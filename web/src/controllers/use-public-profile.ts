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
import { ApiError } from "@/lib/api";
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
import { useOnPostDeleted } from "./post-events";

export type ProfileLoadError = "not_found" | "failed";

/** A post as a tile: its first picture, a carousel mark for several. */
export function postTile(post: Post, reposted = false): ProfileTileData {
  const first = post.media[0];
  return {
    id: post.id,
    kind: "post",
    src: first?.url ?? null,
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
          }
          if (savedPage) {
            seedEngagement(savedPage.items);
            setSaved(savedPage.items);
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
  }, [username, attempt, expectSelf]);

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
    setAttempt((n) => n + 1);
  });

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

  /** Refresh the saved grid (after unsave from the grid, etc.). */
  const reloadSaved = useCallback(async () => {
    const page = await profilesRepo.saved();
    seedEngagement(page.items);
    setSaved(page.items);
  }, []);

  /**
   * Re-sync one grid tile from the server when the post modal closes —
   * modal like/save/comment mutations live in the modal's own usePost
   * (PR #103 review; same seam as useFeed.syncPost). Saved membership can
   * flip in the modal, so the self-only saved grid refreshes wholesale.
   */
  const syncPost = useCallback(
    async (id: string) => {
      try {
        const fresh = await postsRepo.get(id);
        seedEngagement([fresh]);
        setPosts((prev) => prev.map((p) => (p.id === id ? fresh : p)));
        if (profile?.viewer_is_self) {
          await reloadSaved();
        }
      } catch {
        // keep the rendered tiles; the next load converges them
      }
    },
    [profile, reloadSaved],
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
    reloadSaved,
    syncPost,
  };
}

export type ProfileTilesState =
  | { status: "loading" }
  | { status: "error" }
  | { status: "ready"; tiles: ProfileTileData[] };

/**
 * The Reels, Reposts, Tagged and Shop tabs. Tagged lists the looks the
 * account is tagged in; like the phone app it keeps the posts, not Reels.
 */
export function useProfileTiles(
  username: string,
  tab: ProfileTab,
  enabled: boolean,
): { state: ProfileTilesState; retry: () => void } {
  const [attempt, setAttempt] = useState(0);
  const key = `${username}:${tab}:${attempt}`;
  const [settled, setSettled] = useState<{
    key: string;
    tiles: ProfileTileData[] | null;
  } | null>(null);
  const wanted = enabled && tab !== "looks";
  // A block or unblock re-reads the tab: the server drops the blocked pair's
  // Reels and reposted looks.
  useOnBlockChange(() => setAttempt((n) => n + 1));
  useOnPostDeleted(() => setAttempt((n) => n + 1));

  useEffect(() => {
    if (!wanted) return;
    let cancelled = false;
    const load: Promise<ProfileTileData[]> =
      tab === "reels"
        ? profilesRepo
            .reels(username)
            .then((page) => page.items.map((reel) => reelTile(reel)))
        : tab === "reposts"
          ? profilesRepo
              .reposts(username)
              .then((page) =>
                page.items.map((item) =>
                  isReel(item) ? reelTile(item, true) : postTile(item, true),
                ),
              )
          : tab === "shop"
            ? shopRepo.get(username).then((shop) =>
                shop.items.map((item): ProfileTileData => ({
                  id: item.id,
                  kind: "post",
                  src: item.image_url,
                  alt: item.name,
                  href: item.url,
                })),
              )
            : profilesRepo
                .tagged(username)
                .then((page) =>
                  page.items
                    .filter((item) => !isReel(item))
                    .map((item) => postTile(item as Post)),
                );
    load.then(
      (tiles) => {
        if (!cancelled) setSettled({ key, tiles });
      },
      () => {
        if (!cancelled) setSettled({ key, tiles: null });
      },
    );
    return () => {
      cancelled = true;
    };
  }, [wanted, key, username, tab]);

  const retry = useCallback(() => setAttempt((n) => n + 1), []);
  const state: ProfileTilesState =
    settled?.key !== key
      ? { status: "loading" }
      : settled.tiles === null
        ? { status: "error" }
        : { status: "ready", tiles: settled.tiles };
  return { state, retry };
}

/** Followers/following lists of the dialog — fetched when it opens. */
export function useFollowList(
  username: string,
  kind: "followers" | "following",
  open: boolean,
) {
  const [attempt, setAttempt] = useState(0);
  const [rows, setRows] = useState<UserSummary[]>([]);
  const followed = useStoreItems(followStore);
  const shownRows = useMemo(
    () => rows.map((r) => withFollow(r, followed)),
    [rows, followed],
  );
  const [settled, setSettled] = useState<{
    attempt: number;
    failed: boolean;
  } | null>(null);
  // Derived, not stateful — keeps setState out of the effect body.
  const loading = open && settled?.attempt !== attempt;
  const failed = settled?.attempt === attempt && settled.failed;

  useEffect(() => {
    if (!open) return;
    let cancelled = false;
    const request =
      kind === "followers"
        ? profilesRepo.followers(username)
        : profilesRepo.following(username);
    request.then(
      (page) => {
        if (cancelled) return;
        seedFollows(page.items);
        setRows(page.items);
        setSettled({ attempt, failed: false });
      },
      () => {
        if (!cancelled) setSettled({ attempt, failed: true });
      },
    );
    return () => {
      cancelled = true;
    };
  }, [open, attempt, kind, username]);

  const retry = useCallback(() => setAttempt((n) => n + 1), []);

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

  return { rows: shownRows, loading, failed, retry, toggleFollow };
}

/** Whether a designer has a Cueprise store connected (the Shop tab shows). */
export function useHasShop(username: string): boolean {
  const [has, setHas] = useState(false);
  useEffect(() => {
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
  }, [username]);
  return has;
}
