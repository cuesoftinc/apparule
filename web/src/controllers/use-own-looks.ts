"use client";

// The looks an account can tag a story or a Reel with: its own posts that
// carry a price (the phone's rule), newest first.
import { useCallback, useEffect, useState } from "react";
import { lookTitle } from "@/lib/look-title";
import { profilesRepo } from "@/models/repositories/profiles-repo";

export interface OwnLook {
  postId: string;
  title: string;
  priceMinor: number | null;
  currency: string;
  thumbUrl: string | null;
}

export type OwnLooksState =
  | { status: "loading" }
  | { status: "ready"; looks: OwnLook[] }
  | { status: "error" };

export function useOwnLooks(username: string | null, enabled: boolean) {
  const [attempt, setAttempt] = useState(0);
  // The answer belongs to one account and one try; another is loading.
  const tryKey = `${username}:${attempt}`;
  const [answer, setAnswer] = useState<{
    key: string;
    state: OwnLooksState;
  } | null>(null);
  const state: OwnLooksState =
    answer?.key === tryKey ? answer.state : { status: "loading" };

  useEffect(() => {
    if (!enabled || !username) return;
    let live = true;
    profilesRepo.posts(username).then(
      (page) => {
        if (!live) return;
        const looks = page.items
          .filter((post) => post.base_price_cents !== null)
          .map((post) => ({
            postId: post.id,
            title: lookTitle(post.caption),
            priceMinor: post.base_price_cents,
            currency: post.currency,
            thumbUrl: post.media[0]?.url ?? null,
          }));
        setAnswer({ key: tryKey, state: { status: "ready", looks } });
      },
      () => {
        if (live) setAnswer({ key: tryKey, state: { status: "error" } });
      },
    );
    return () => {
      live = false;
    };
  }, [username, enabled, tryKey]);

  const reload = useCallback(() => setAttempt((n) => n + 1), []);
  return { state, reload };
}
