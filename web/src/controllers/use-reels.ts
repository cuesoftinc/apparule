"use client";

// Reels controller: owns the list per tab, the current index, optimistic
// like, save, repost and follow (MI-18: flip first, roll back on failure, kept
// in the shared stores so every screen showing the item agrees) and
// the batched Reel views. Views render from it and never fetch.
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import type { Reel, ReelsTab } from "@/models/entities/reel";
import {
  engagementStore,
  followStore,
  hiddenStore,
  seedEngagement,
  seedFollows,
  setEngagement,
  setFollow,
  useStoreItems,
  withEngagement,
  withFollow,
} from "@/lib/optimistic";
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
  /** The Reel a tap or a link named: it leads the For You list (mobile parity). */
  leadId?: string | null;
}

/** The named Reel's read: pending, the Reel, or none (gone or not a Reel). */
type Lead = { id: string; reel: Reel | null; pending: boolean };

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

function seedReels(reels: Reel[]) {
  seedEngagement(reels);
  seedFollows(
    reels.map((r) => ({
      username: r.designer.username,
      viewer_follows: r.designer.viewer_follows,
    })),
  );
}

export function useReels(tab: ReelsTab, options: UseReelsOptions = {}) {
  const leadId = options.leadId ?? null;
  const [stored, setList] = useState<ListState>(INITIAL);
  const [lead, setLead] = useState<Lead | null>(() =>
    leadId ? { id: leadId, reel: null, pending: true } : null,
  );
  const engagement = useStoreItems(engagementStore);
  const followed = useStoreItems(followStore);
  const hidden = useStoreItems(hiddenStore);
  // The named Reel leads For You, even when the list is empty or failed; one
  // that cannot be read leaves the list as it is.
  const leading = tab === "reels" ? lead : null;
  const list = useMemo<ListState>(
    () => ({
      ...stored,
      loading: stored.loading || leading?.pending === true,
      error: stored.error && !leading?.reel,
      reels: (leading?.reel
        ? [
            leading.reel,
            ...stored.reels.filter((r) => r.id !== leading.reel?.id),
          ]
        : stored.reels
      )
        .filter((r) => hidden.get(r.id)?.hidden !== true)
        .map((r) => {
          const shown = withEngagement(r, engagement);
          const follow = withFollow(
            {
              username: r.designer.username,
              viewer_follows: r.designer.viewer_follows,
            },
            followed,
          );
          return follow.viewer_follows === r.designer.viewer_follows
            ? shown
            : {
                ...shown,
                designer: {
                  ...shown.designer,
                  viewer_follows: follow.viewer_follows,
                },
              };
        }),
    }),
    [stored, leading, engagement, followed, hidden],
  );
  const [indexState, setIndexState] = useState(0);
  // A hidden Reel leaves the list and the next one slides into its place; the last one steps back.
  const index = Math.min(indexState, Math.max(list.reels.length - 1, 0));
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
        seedReels(page.items);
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
    if (!leadId) return;
    let live = true;
    reelsRepo.get(leadId).then(
      (reel) => {
        if (!live) return;
        if (reel) seedReels([reel]);
        setLead({ id: leadId, reel, pending: false });
      },
      () => {
        if (live) setLead({ id: leadId, reel: null, pending: false });
      },
    );
    return () => {
      live = false;
    };
  }, [leadId]);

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
        seedReels(page.items);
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
    setLead((l) => (l?.reel?.id === id ? { ...l, reel: fn(l.reel) } : l));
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
  function reelOf(id: string): Reel | undefined {
    return list.reels.find((r) => r.id === id);
  }

  function setLiked(id: string, on: boolean) {
    const reel = reelOf(id);
    if (!reel) return;
    void setEngagement("like", reel, on, (want) =>
      want ? reelsRepo.like(id) : reelsRepo.unlike(id),
    ).catch(() => fail("like", () => setLiked(id, on)));
  }

  function setSaved(id: string, on: boolean) {
    const reel = reelOf(id);
    if (!reel) return;
    void setEngagement("save", reel, on, (want) =>
      want ? reelsRepo.save(id) : reelsRepo.unsave(id),
    ).catch(() => fail("save", () => setSaved(id, on)));
  }

  function setReposted(id: string, on: boolean) {
    const reel = reelOf(id);
    if (!reel) return;
    void setEngagement(
      "repost",
      reel,
      on,
      async (want) =>
        (await (want ? reelsRepo.repost(id) : reelsRepo.unrepost(id)))
          .repost_count,
    ).then(
      () => {
        if (on) {
          noticeRef.current?.({
            kind: "success",
            message: N_("Reposted to your profile"),
            undo: () => setReposted(id, false),
          });
        }
      },
      () => fail("repost", () => setReposted(id, on)),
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
    const reel = list.reels.find(
      (r) => r.designer.username === designerUsername,
    );
    void setFollow(
      designerUsername,
      { viewer_follows: reel?.designer.viewer_follows },
      on,
      (want) =>
        want
          ? reelsRepo.follow(designerUsername)
          : reelsRepo.unfollow(designerUsername),
    ).catch(() => fail("follow", () => setFollowing(designerUsername, on)));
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

  /** A deleted replay leaves the list; the next reel takes its place. */
  const drop = useCallback((id: string) => {
    setList((s) => ({ ...s, reels: s.reels.filter((r) => r.id !== id) }));
    setLead((l) => (l?.reel?.id === id ? null : l));
  }, []);

  return {
    patch,
    drop,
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
