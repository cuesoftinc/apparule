"use client";

// Suggested-designers controller (B1 right column): designers the viewer
// doesn't follow, with the optimistic MI-7 Follow morph. Following one
// keeps the row (morphed to "Following") so the unfollow confirm works.
import { useCallback, useEffect, useMemo, useState } from "react";
import type { UserSummary } from "@/models";
import {
  followStore,
  seedFollows,
  setFollow,
  useStoreItems,
  withFollow,
} from "@/lib/optimistic";
import { designerRepo } from "@/models/repositories/designer-repo";
import { postsRepo } from "@/models/repositories/posts-repo";
import { useOnBlockChange } from "./block-events";

export function useSuggestions() {
  const [stored, setRows] = useState<UserSummary[]>([]);
  const followed = useStoreItems(followStore);
  const rows = useMemo(
    () => stored.map((r) => withFollow(r, followed)),
    [stored, followed],
  );
  const [loading, setLoading] = useState(true);
  // Bumped by the post-block step, so a blocked designer leaves the list.
  const [attempt, setAttempt] = useState(0);
  useOnBlockChange(() => setAttempt((n) => n + 1));

  useEffect(() => {
    let cancelled = false;
    designerRepo.suggested().then(
      (page) => {
        if (cancelled) return;
        seedFollows(page.items);
        setRows(page.items);
        setLoading(false);
      },
      () => {
        if (!cancelled) setLoading(false);
      },
    );
    return () => {
      cancelled = true;
    };
  }, [attempt]);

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

  return { rows, loading, toggleFollow };
}
