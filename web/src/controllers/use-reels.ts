"use client";

// Reels controller: owns the list per tab, the current index, optimistic
// like, save, repost and follow (MI-18: flip first, roll back on failure) and
// the batched Reel views. Views render from it and never fetch.
import { useCallback, useEffect, useRef, useState } from "react";
import type { Reel, ReelsTab } from "@/models/entities/reel";
import { reelsRepo } from "@/models/repositories/reels-repo";
import { useOnBlockChange } from "./block-events";
import { N_ } from "@/i18n/marker";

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
  like: N_("Couldn’t like this Reel"),
  save: N_("Couldn’t save this Reel"),
  repost: N_("Couldn’t repost"),
  follow: N_("Couldn’t follow"),
  share: N_("Couldn’t share this Reel"),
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

  // The post-block step: the blocked person's Reels leave at once.
  useOnBlockChange(() => retry());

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

  // Each action sets an explicit target, so a retry or an Undo repeats the
  // intent through the same closure and never flips from stale state.
  function setLiked(id: string, on: boolean) {
    const apply = (value: boolean) =>
      patch(id, (r) =>
        r.liked === value
          ? r
          : { ...r, liked: value, like_count: r.like_count + (value ? 1 : -1) },
      );
    apply(on);
    const call = on ? reelsRepo.like(id) : reelsRepo.unlike(id);
    void call.catch(() => {
      apply(!on);
      fail("like", () => setLiked(id, on));
    });
  }

  function setSaved(id: string, on: boolean) {
    const apply = (value: boolean) =>
      patch(id, (r) =>
        r.saved === value
          ? r
          : {
              ...r,
              saved: value,
              save_count: Math.max(0, (r.save_count ?? 0) + (value ? 1 : -1)),
            },
      );
    apply(on);
    const call = on ? reelsRepo.save(id) : reelsRepo.unsave(id);
    void call.catch(() => {
      apply(!on);
      fail("save", () => setSaved(id, on));
    });
  }

  function setReposted(id: string, on: boolean) {
    const apply = (value: boolean) =>
      patch(id, (r) =>
        r.reposted === value
          ? r
          : {
              ...r,
              reposted: value,
              repost_count: r.repost_count + (value ? 1 : -1),
            },
      );
    apply(on);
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
            message: N_("Reposted to your profile"),
            undo: () => setReposted(id, false),
          });
        }
      },
      () => {
        apply(!on);
        fail("repost", () => setReposted(id, on));
      },
    );
  }

  const toggleLike = (id: string) => {
    const reel = list.reels.find((r) => r.id === id);
    if (reel) setLiked(id, !reel.liked);
  };
  const toggleSave = (id: string) => {
    const reel = list.reels.find((r) => r.id === id);
    if (reel) setSaved(id, !reel.saved);
  };
  const toggleRepost = (id: string) => {
    const reel = list.reels.find((r) => r.id === id);
    if (reel) setReposted(id, !reel.reposted);
  };

  function setFollowing(designerUsername: string, on: boolean) {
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
      fail("follow", () => setFollowing(designerUsername, on));
    });
  }

  const toggleFollow = (designerUsername: string) => {
    const reel = list.reels.find(
      (r) => r.designer.username === designerUsername,
    );
    if (reel) setFollowing(designerUsername, !reel.designer.viewer_follows);
  };

  function share(id: string) {
    void reelsRepo.share(id).then(
      (result) => patch(id, (r) => ({ ...r, share_count: result.share_count })),
      () => fail("share", () => share(id)),
    );
  }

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
