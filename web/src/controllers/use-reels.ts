"use client";

// Reels controller: owns the list per tab, the current index, optimistic
// like, save, repost and follow (MI-18: flip first, roll back on failure) and
// the batched Reel views. Views render from it and never fetch.
import { useCallback, useEffect, useRef, useState } from "react";
import type { Reel, ReelsTab } from "@/models/entities/reel";
import { reelsRepo } from "@/models/repositories/reels-repo";

export type ReelActionKind = "like" | "save" | "repost" | "follow" | "share";

export interface ReelNotice {
  kind: "success" | "error";
  message: string;
  /** Error notices carry the action to run again. */
  retry?: () => void;
  /** The success notice of a repost carries Undo (SI-8). */
  undo?: () => void;
}

export interface UseReelsOptions {
  onNotice?: (notice: ReelNotice) => void;
}

interface ListState {
  reels: Reel[];
  loading: boolean;
  loadingMore: boolean;
  error: boolean;
  cursor: string | null;
}

const PAGE_SIZE = 6;
const PRELOAD_AT = 2;

const INITIAL: ListState = {
  reels: [],
  loading: true,
  loadingMore: false,
  error: false,
  cursor: null,
};

const FAILURE_COPY: Record<ReelActionKind, string> = {
  like: "Couldn’t like this Reel",
  save: "Couldn’t save this Reel",
  repost: "Couldn’t repost",
  follow: "Couldn’t follow",
  share: "Couldn’t share this Reel",
};

export function useReels(tab: ReelsTab, options: UseReelsOptions = {}) {
  const [list, setList] = useState<ListState>(INITIAL);
  const [index, setIndexState] = useState(0);
  const [tabKey, setTabKey] = useState(tab);
  const watched = useRef(new Map<string, number>());
  const loadingMoreRef = useRef(false);
  const noticeRef = useRef(options.onNotice);
  useEffect(() => {
    noticeRef.current = options.onNotice;
  });

  // A new tab starts from the loading state (set during render, not in an effect).
  if (tabKey !== tab) {
    setTabKey(tab);
    setList(INITIAL);
    setIndexState(0);
  }

  const flushViews = useCallback(() => {
    const batch = [...watched.current.entries()]
      .filter(([, ms]) => ms > 0)
      .map(([post_id, watched_ms]) => ({ post_id, watched_ms }));
    watched.current.clear();
    if (batch.length === 0) return;
    void reelsRepo.views(batch).catch(() => undefined);
  }, []);

  const requestRef = useRef(0);
  const load = useCallback(() => {
    const token = ++requestRef.current;
    return reelsRepo.list(tab, null, PAGE_SIZE).then(
      (page) => {
        if (token !== requestRef.current) return;
        setList({
          reels: page.items,
          loading: false,
          loadingMore: false,
          error: false,
          cursor: page.next_cursor,
        });
      },
      () => {
        if (token !== requestRef.current) return;
        setList({
          reels: [],
          loading: false,
          loadingMore: false,
          error: true,
          cursor: null,
        });
      },
    );
  }, [tab]);

  useEffect(() => {
    void load();
  }, [load]);

  useEffect(() => {
    const flush = () => flushViews();
    window.addEventListener("pagehide", flush);
    return () => {
      window.removeEventListener("pagehide", flush);
      flush();
    };
  }, [flushViews]);

  const retry = useCallback(() => {
    setList(INITIAL);
    void load();
  }, [load]);

  const loadMore = useCallback(() => {
    if (loadingMoreRef.current || !list.cursor) return;
    loadingMoreRef.current = true;
    setList((s) => ({ ...s, loadingMore: true }));
    void reelsRepo.list(tab, list.cursor, PAGE_SIZE).then(
      (page) => {
        loadingMoreRef.current = false;
        setList((s) => ({
          ...s,
          reels: [
            ...s.reels,
            ...page.items.filter((r) => !s.reels.some((x) => x.id === r.id)),
          ],
          loadingMore: false,
          cursor: page.next_cursor,
        }));
      },
      () => {
        loadingMoreRef.current = false;
        setList((s) => ({ ...s, loadingMore: false }));
      },
    );
  }, [tab, list.cursor]);

  const setIndex = useCallback(
    (next: number) => {
      setIndexState((current) => {
        const clamped = Math.max(0, Math.min(next, list.reels.length - 1));
        if (clamped !== current) flushViews();
        return clamped;
      });
    },
    [list.reels.length, flushViews],
  );

  const go = useCallback(
    (delta: 1 | -1) => setIndex(index + delta),
    [index, setIndex],
  );

  useEffect(() => {
    if (list.reels.length - index <= PRELOAD_AT) loadMore();
  }, [index, list.reels.length, loadMore]);

  const patch = useCallback((id: string, fn: (reel: Reel) => Reel) => {
    setList((s) => ({
      ...s,
      reels: s.reels.map((r) => (r.id === id ? fn(r) : r)),
    }));
  }, []);

  const fail = useCallback((kind: ReelActionKind, retry: () => void) => {
    noticeRef.current?.({
      kind: "error",
      message: FAILURE_COPY[kind],
      retry,
    });
  }, []);

  const toggleLike = useCallback(
    (id: string) => {
      const reel = list.reels.find((r) => r.id === id);
      if (!reel) return;
      const on = !reel.liked;
      patch(id, (r) => ({
        ...r,
        liked: on,
        like_count: r.like_count + (on ? 1 : -1),
      }));
      const call = on ? reelsRepo.like(id) : reelsRepo.unlike(id);
      void call.catch(() => {
        patch(id, (r) => ({
          ...r,
          liked: !on,
          like_count: r.like_count + (on ? -1 : 1),
        }));
        fail("like", () => toggleLikeRef.current(id));
      });
    },
    [list.reels, patch, fail],
  );
  const toggleLikeRef = useRef(toggleLike);
  useEffect(() => {
    toggleLikeRef.current = toggleLike;
  });

  const toggleSave = useCallback(
    (id: string) => {
      const reel = list.reels.find((r) => r.id === id);
      if (!reel) return;
      const on = !reel.saved;
      patch(id, (r) => ({ ...r, saved: on }));
      const call = on ? reelsRepo.save(id) : reelsRepo.unsave(id);
      void call.catch(() => {
        patch(id, (r) => ({ ...r, saved: !on }));
        fail("save", () => toggleSaveRef.current(id));
      });
    },
    [list.reels, patch, fail],
  );
  const toggleSaveRef = useRef(toggleSave);
  useEffect(() => {
    toggleSaveRef.current = toggleSave;
  });

  const toggleRepost = useCallback(
    (id: string) => {
      const reel = list.reels.find((r) => r.id === id);
      if (!reel) return;
      const on = !reel.reposted;
      patch(id, (r) => ({
        ...r,
        reposted: on,
        repost_count: r.repost_count + (on ? 1 : -1),
      }));
      const call = on ? reelsRepo.repost(id) : reelsRepo.unrepost(id);
      void call.then(
        (result) => {
          patch(id, (r) => ({
            ...r,
            reposted: result.reposted,
            repost_count: result.repost_count,
          }));
          if (on) {
            noticeRef.current?.({
              kind: "success",
              message: "Reposted to your profile",
              undo: () => toggleRepostRef.current(id),
            });
          }
        },
        () => {
          patch(id, (r) => ({
            ...r,
            reposted: !on,
            repost_count: r.repost_count + (on ? -1 : 1),
          }));
          fail("repost", () => toggleRepostRef.current(id));
        },
      );
    },
    [list.reels, patch, fail],
  );
  const toggleRepostRef = useRef(toggleRepost);
  useEffect(() => {
    toggleRepostRef.current = toggleRepost;
  });

  const toggleFollow = useCallback(
    (designerUsername: string) => {
      const reel = list.reels.find(
        (r) => r.designer.username === designerUsername,
      );
      if (!reel) return;
      const on = !reel.designer.viewer_follows;
      const set = (value: boolean) =>
        setList((s) => ({
          ...s,
          reels: s.reels.map((r) =>
            r.designer.username === designerUsername
              ? { ...r, designer: { ...r.designer, viewer_follows: value } }
              : r,
          ),
        }));
      set(on);
      const call = on
        ? reelsRepo.follow(designerUsername)
        : reelsRepo.unfollow(designerUsername);
      void call.catch(() => {
        set(!on);
        fail("follow", () => toggleFollowRef.current(designerUsername));
      });
    },
    [list.reels, fail],
  );
  const toggleFollowRef = useRef(toggleFollow);
  useEffect(() => {
    toggleFollowRef.current = toggleFollow;
  });

  const share = useCallback(
    (id: string) => {
      void reelsRepo.share(id).then(
        (result) =>
          patch(id, (r) => ({ ...r, share_count: result.share_count })),
        () => fail("share", () => shareRef.current(id)),
      );
    },
    [patch, fail],
  );
  const shareRef = useRef(share);
  useEffect(() => {
    shareRef.current = share;
  });

  const recordWatched = useCallback((id: string, ms: number) => {
    const prev = watched.current.get(id) ?? 0;
    if (ms > prev) watched.current.set(id, Math.round(ms));
  }, []);

  /** Comment count follows the thread (a posted comment adds one). */
  const bumpComments = useCallback(
    (id: string, delta: number) =>
      patch(id, (r) => ({ ...r, comment_count: r.comment_count + delta })),
    [patch],
  );

  return {
    reels: list.reels,
    current: list.reels[index] ?? null,
    index,
    loading: list.loading,
    loadingMore: list.loadingMore,
    error: list.error,
    retry,
    go,
    setIndex,
    toggleLike,
    toggleSave,
    toggleRepost,
    toggleFollow,
    share,
    recordWatched,
    bumpComments,
  };
}
