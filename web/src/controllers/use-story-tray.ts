"use client";

// Story tray controller (D-0 FD1): the ring row above the feed. Loading,
// error and empty are separate so the view mirrors each Figma state.
import { useCallback, useEffect, useState } from "react";
import type { StoryTrayItem } from "@/models";
import { storiesRepo } from "@/models/repositories/stories-repo";
import { onPosted } from "./creator-events";
import { useOnBlockChange } from "./block-events";

export interface StoryTrayState {
  items: StoryTrayItem[];
  loading: boolean;
  error: boolean;
}

export function useStoryTray() {
  const [state, setState] = useState<StoryTrayState>({
    items: [],
    loading: true,
    error: false,
  });

  const load = useCallback(
    () =>
      storiesRepo.tray().then(
        (page) => setState({ items: page.items, loading: false, error: false }),
        () => setState({ items: [], loading: false, error: true }),
      ),
    [],
  );

  useEffect(() => {
    void load();
  }, [load]);

  // A story just posted joins the own ring without the tray blinking.
  useEffect(
    () =>
      onPosted((kind) => {
        if (kind === "story") void load();
      }),
    [load],
  );

  const reload = useCallback(() => {
    setState((s) => ({ ...s, loading: true, error: false }));
    return load();
  }, [load]);

  // The post-block step: the blocked person's ring leaves at once.
  useOnBlockChange(() => void load());

  /** The viewer finished (or opened) an account's stories: its ring turns grey. */
  const markAccountSeen = useCallback((username: string) => {
    setState((s) => ({
      ...s,
      items: s.items.map((i) =>
        i.account.username === username ? { ...i, unseen: false } : i,
      ),
    }));
  }, []);

  return { ...state, reload, markAccountSeen };
}
