"use client";

// Live at scale controllers: the running order a viewer shops from, the host's
// runway controls and the highlights of an ended show. Views never fetch.
import { useCallback, useEffect, useState } from "react";
import type { LiveHighlight, LiveLook } from "@/models/entities/live";
import { liveScaleRepo } from "@/models/repositories/live-scale-repo";
import { useLoad } from "./use-load";

/** How often a room re-reads its running order. */
export const LOOKS_POLL_MS = 6000;

/** The running order of a stream, polled; a failed read keeps the last one. */
function usePolledLooks(id: string, enabled: boolean) {
  const [looks, setLooks] = useState<LiveLook[]>([]);
  useEffect(() => {
    if (!enabled) return;
    let alive = true;
    const read = () =>
      liveScaleRepo.looks(id).then(
        (items) => alive && setLooks(items),
        () => undefined,
      );
    void read();
    const timer = setInterval(read, LOOKS_POLL_MS);
    return () => {
      alive = false;
      clearInterval(timer);
    };
  }, [id, enabled]);
  return { looks, setLooks };
}

/** The running order of a stream; a failed read keeps the last one. */
export function useLiveLooks(id: string, enabled: boolean) {
  return usePolledLooks(id, enabled).looks;
}

export type RunwayNote =
  "look" | "clip" | "order" | "hidden" | "muted" | "failed" | null;

/** The host's live controls: the next look, the running order, and a clip of the last seconds. */
export function useHostRunway(
  id: string,
  startedAt: string | null,
  enabled = true,
) {
  const { looks, setLooks } = usePolledLooks(id, enabled);
  const [note, setNote] = useState<RunwayNote>(null);

  const showNext = useCallback(async () => {
    if (looks.length === 0) return;
    const at = looks.findIndex((l) => l.current);
    const next = looks[(at + 1) % looks.length];
    try {
      await liveScaleRepo.showLook(id, next.id);
      setNote("look");
    } catch {
      setNote("failed");
    }
  }, [id, looks]);

  const clipLast = useCallback(
    async (seconds = 30) => {
      const elapsed = startedAt
        ? Math.floor((Date.now() - Date.parse(startedAt)) / 1000)
        : 0;
      const end = Math.max(seconds, elapsed);
      try {
        await liveScaleRepo.clip(id, Math.max(0, end - seconds), end);
        setNote("clip");
      } catch {
        setNote("failed");
      }
    },
    [id, startedAt],
  );

  /** Sets the running order to these post ids, in this order. */
  const setOrder = useCallback(
    async (postIds: string[]) => {
      try {
        setLooks(await liveScaleRepo.setLooks(id, postIds));
        setNote("order");
        return true;
      } catch {
        setNote("failed");
        return false;
      }
    },
    [id, setLooks],
  );

  return { looks, note, notify: setNote, showNext, clipLast, setOrder };
}

/** The host's moderation of the chat: hide a comment, mute a viewer; `notify` shows what happened. */
export function useHostModeration(
  id: string,
  notify: (note: RunwayNote) => void,
) {
  const [hidden, setHidden] = useState<ReadonlySet<string>>(new Set());
  const [muted, setMuted] = useState<ReadonlySet<string>>(new Set());

  const hide = useCallback(
    async (commentId: string) => {
      setHidden((s) => new Set(s).add(commentId));
      try {
        await liveScaleRepo.hideComment(id, commentId);
        notify("hidden");
      } catch {
        setHidden((s) => {
          const next = new Set(s);
          next.delete(commentId);
          return next;
        });
        notify("failed");
      }
    },
    [id, notify],
  );

  const mute = useCallback(
    async (accountId: string) => {
      setMuted((s) => new Set(s).add(accountId));
      try {
        await liveScaleRepo.mute(id, accountId);
        notify("muted");
      } catch {
        setMuted((s) => {
          const next = new Set(s);
          next.delete(accountId);
          return next;
        });
        notify("failed");
      }
    },
    [id, notify],
  );

  return { hidden, muted, hide, mute };
}

/** The highlights of a show, with posting a ready one as a reel. */
export function useHighlights(id: string) {
  const { state, reload } = useLoad<LiveHighlight[]>(
    () => liveScaleRepo.highlights(id),
    id,
  );
  const post = useCallback(
    async (hid: string) => {
      await liveScaleRepo.postHighlight(id, hid);
      reload();
    },
    [id, reload],
  );
  const discard = useCallback(
    async (hid: string) => {
      await liveScaleRepo.discardHighlight(id, hid);
      reload();
    },
    [id, reload],
  );
  return { state, reload, post, discard };
}
