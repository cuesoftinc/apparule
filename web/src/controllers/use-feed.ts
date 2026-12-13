"use client";

// Feed controller — owns feed state; PostCard views render from it.
// Likes/saves/reposts are optimistic everywhere (MI-18) through the shared
// engagement store: flip first, roll back on failure (the view layer
// re-toasts with Retry).
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import type { Post } from "@/models";
import {
  engagementStore,
  hiddenIds,
  hiddenStore,
  seedEngagement,
  setEngagement,
  useStoreItems,
  withEngagement,
} from "@/lib/optimistic";
import {
  feedRepo,
  type ExploreFilters,
  type FeedTab,
} from "@/models/repositories/feed-repo";
import { postsRepo } from "@/models/repositories/posts-repo";
import { useOnBlockChange } from "./block-events";
import { useOnModelTags, withModelTags } from "./model-tag-events";
import {
  useOnPostDeleted,
  useOnPostEdited,
  useOnPostRestored,
  withEdit,
} from "./post-events";
import { useRefreshOnFocus } from "./use-refresh-on-focus";

export interface FeedState {
  posts: Post[];
  loading: boolean;
  loadingMore: boolean;
  error: string | null;
  /**
   * A cursor page failed (PR #103 review): the observed cards are still
   * intersecting, so the MI-6 observer won't re-fire on its own — the
   * view renders an explicit retry that calls loadMore again.
   */
  loadMoreError: boolean;
  /** MI-6: caught-up divider once the ranked page is exhausted. */
  caughtUp: boolean;
}

/** Feed page size: the API's default page (api.md §4); more load a screen before the end. */
export const FEED_PAGE_SIZE = 20;

export function useFeed(
  mode: "feed" | "explore" = "feed",
  filters?: ExploreFilters,
  tab: FeedTab = "following",
  enabled = true,
) {
  const [state, setState] = useState<FeedState>({
    posts: [],
    loading: true,
    loadingMore: false,
    error: null,
    loadMoreError: false,
    caughtUp: false,
  });
  const cursorRef = useRef<string | null>(null);
  const loadingMoreRef = useRef(false);
  const failedRef = useRef(false);
  const firstIdsRef = useRef<Set<string>>(new Set());
  const filtersKey = JSON.stringify(filters ?? {});
  // Accounts blocked while this list is open stay out of every page it reads.
  const blockedRef = useRef<Set<string>>(new Set());
  const unblocked = useCallback(
    (items: Post[]) =>
      blockedRef.current.size === 0
        ? items
        : items.filter(
            (p) =>
              !blockedRef.current.has(p.designer.username) &&
              !blockedRef.current.has(p.reposted_by?.account.username ?? ""),
          ),
    [],
  );

  // Effect-safe fetch (react-hooks/set-state-in-effect): setState only in
  // promise callbacks; `loading` starts true and reload() re-arms it from
  // event handlers.
  const load = useCallback(() => {
    const request =
      mode === "feed"
        ? feedRepo.feed(undefined, FEED_PAGE_SIZE, tab)
        : feedRepo.explore(JSON.parse(filtersKey));
    return request.then(
      (page) => {
        seedEngagement(page.items);
        cursorRef.current = page.next_cursor;
        firstIdsRef.current = new Set(page.items.map((p) => p.id));
        failedRef.current = false;
        setState({
          posts: unblocked(page.items),
          loading: false,
          loadingMore: false,
          error: null,
          loadMoreError: false,
          caughtUp: page.next_cursor === null,
        });
      },
      (e: unknown) => {
        setState((s) => ({
          ...s,
          loading: false,
          error: e instanceof Error ? e.message : "Failed to load feed",
        }));
      },
    );
  }, [mode, filtersKey, tab, unblocked]);

  useEffect(() => {
    if (enabled) void load();
  }, [load, enabled]);

  /** Event-handler refresh: shows the skeleton again, then refetches. */
  const reload = useCallback(() => {
    setState((s) => ({ ...s, loading: true, error: null }));
    return load();
  }, [load]);

  // The post-block step: the blocked person's looks leave at once.
  useOnBlockChange((change) => {
    if (!enabled) return;
    if (change.blocked) blockedRef.current.add(change.username);
    else blockedRef.current.delete(change.username);
    setState((s) => ({ ...s, posts: unblocked(s.posts) }));
    void load();
  });

  useOnModelTags((change) =>
    setState((s) => ({
      ...s,
      posts: s.posts.map((p) => withModelTags(p, change)),
    })),
  );

  useOnPostEdited((edited) =>
    setState((s) => ({ ...s, posts: s.posts.map((p) => withEdit(p, edited)) })),
  );

  // A deleted look leaves every list without a reload.
  useOnPostDeleted((postId) =>
    setState((s) => ({ ...s, posts: s.posts.filter((p) => p.id !== postId) })),
  );

  // A delete that failed: the list reads again so the post is back in place.
  useOnPostRestored(() => void load());

  /** The scroll asks for the next page; only the retry control asks again after a failure. */
  const loadMore = useCallback(
    async (retry = false) => {
      if (failedRef.current && !retry) return;
      const cursor = cursorRef.current;
      // The MI-6 intersection prefetch can re-fire while a page is in
      // flight — the ref gate keeps one request per cursor.
      if (!cursor || loadingMoreRef.current) return;
      loadingMoreRef.current = true;
      failedRef.current = false;
      setState((s) => ({ ...s, loadingMore: true, loadMoreError: false }));
      try {
        const page =
          mode === "feed"
            ? await feedRepo.feed(cursor, FEED_PAGE_SIZE, tab)
            : await feedRepo.explore(JSON.parse(filtersKey), cursor);
        seedEngagement(page.items);
        cursorRef.current = page.next_cursor;
        setState((s) => ({
          ...s,
          posts: [
            ...s.posts,
            ...unblocked(page.items).filter(
              (p) => !s.posts.some((x) => x.id === p.id),
            ),
          ],
          loadingMore: false,
          caughtUp: page.next_cursor === null,
        }));
      } catch {
        // The failed page stays reachable through the view's retry control
        // — the observer alone won't re-fire while the same cards remain
        // intersecting (PR #103 review).
        failedRef.current = true;
        setState((s) => ({ ...s, loadingMore: false, loadMoreError: true }));
      } finally {
        loadingMoreRef.current = false;
      }
    },
    [mode, filtersKey, tab, unblocked],
  );

  /** Reads page one again without a loading state (tab return); the loaded pages stay. */
  const refresh = useCallback(async () => {
    if (loadingMoreRef.current) return;
    try {
      const page =
        mode === "feed"
          ? await feedRepo.feed(undefined, FEED_PAGE_SIZE, tab)
          : await feedRepo.explore(JSON.parse(filtersKey));
      const heldFirst = firstIdsRef.current;
      firstIdsRef.current = new Set(page.items.map((p) => p.id));
      setState((s) => {
        if (s.loading || s.error) return s;
        const tail = s.posts.filter(
          (p) => !heldFirst.has(p.id) && !page.items.some((x) => x.id === p.id),
        );
        if (tail.length === 0) cursorRef.current = page.next_cursor;
        return {
          ...s,
          posts: [...page.items, ...tail],
          caughtUp: tail.length === 0 ? page.next_cursor === null : s.caughtUp,
        };
      });
    } catch {
      // keep the rendered posts; the next return converges them
    }
  }, [mode, filtersKey, tab]);
  useRefreshOnFocus(refresh, enabled && mode === "feed");

  /**
   * Re-sync one rendered item from the server — the in-app post modal
   * (PostDetailView over its own usePost) mutates likes/saves/comments
   * independently, so the owning list refreshes that post when the modal
   * closes; the feed card never shows stale counts (PR #102 review).
   */
  const syncPost = useCallback(async (id: string) => {
    try {
      const fresh = await postsRepo.get(id);
      seedEngagement([fresh]);
      setState((s) => ({
        ...s,
        posts: s.posts.map((p) => (p.id === id ? fresh : p)),
      }));
    } catch {
      // keep the rendered item; the next reload converges it
    }
  }, []);

  /** Optimistic like toggle (MI-1/MI-2 + MI-18 rollback). */
  const toggleLike = useCallback(
    (post: Post) =>
      setEngagement(
        "like",
        post,
        !post.liked,
        (on) => (on ? postsRepo.like(post.id) : postsRepo.unlike(post.id)),
        () => new Error("like_failed"),
      ),
    [],
  );

  /** Optimistic save toggle (MI-3 + MI-18 rollback). */
  const toggleSave = useCallback(
    (post: Post) =>
      setEngagement(
        "save",
        post,
        !post.saved,
        (on) => (on ? postsRepo.save(post.id) : postsRepo.unsave(post.id)),
        () => new Error("save_failed"),
      ),
    [],
  );

  /** Optimistic repost toggle (C43 + MI-18 rollback). */
  const toggleRepost = useCallback(
    (post: Post) =>
      setEngagement(
        "repost",
        post,
        !post.reposted,
        async (on) =>
          (await (on ? postsRepo.repost(post.id) : postsRepo.unrepost(post.id)))
            .repost_count,
        () => new Error("repost_failed"),
      ),
    [],
  );

  const local = useStoreItems(engagementStore);
  const hidden = useStoreItems(hiddenStore);
  const posts = useMemo(() => {
    const gone = hiddenIds(hidden);
    return state.posts
      .filter((p) => !gone.has(p.id))
      .map((p) => withEngagement(p, local));
  }, [state.posts, local, hidden]);

  return {
    ...state,
    posts,
    reload,
    refresh,
    loadMore,
    syncPost,
    toggleLike,
    toggleSave,
    toggleRepost,
  };
}
