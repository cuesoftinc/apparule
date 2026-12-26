"use client";

// Story viewer controller (D-1 ST1/ST2): one account's stories, seen marks,
// the viewer list for the author, delete and reply. Playback timing lives in
// the view; this owns data and optimistic seen/delete.
import { useCallback, useEffect, useRef, useState } from "react";
import type {
  Story,
  StoryReaction,
  StoryViewerPage,
  StoryViewers,
} from "@/models";
import { ApiError } from "@/lib/api";
import { storiesRepo } from "@/models/repositories/stories-repo";

export type StoryLoad = "loading" | "ready" | "error" | "unavailable";

export function useStoryViewer(username: string) {
  const [stories, setStories] = useState<Story[]>([]);
  const [status, setStatus] = useState<StoryLoad>("loading");
  const [attempt, setAttempt] = useState(0);
  const seenSent = useRef(new Set<string>());
  const storiesRef = useRef<Story[]>([]);
  useEffect(() => {
    storiesRef.current = stories;
  }, [stories]);

  useEffect(() => {
    let cancelled = false;
    storiesRepo.forAccount(username).then(
      (page) => {
        if (cancelled) return;
        setStories(page.items);
        setStatus(page.items.length === 0 ? "unavailable" : "ready");
      },
      (e: unknown) => {
        if (cancelled) return;
        setStatus(
          e instanceof ApiError && (e.status === 404 || e.status === 410)
            ? "unavailable"
            : "error",
        );
      },
    );
    return () => {
      cancelled = true;
    };
  }, [username, attempt]);

  const retry = useCallback(() => {
    setStatus("loading");
    setAttempt((n) => n + 1);
  }, []);

  /** Marks a story seen once per open (POST /stories/views). */
  const markSeen = useCallback((id: string) => {
    if (seenSent.current.has(id)) return;
    seenSent.current.add(id);
    void storiesRepo.markSeen([id]).catch(() => undefined);
    setStories((all) =>
      all.map((s) => (s.id === id ? { ...s, seen: true } : s)),
    );
  }, []);

  /** The story leaves at once; a failed delete puts it back where it was. */
  const remove = useCallback(async (id: string) => {
    const before = storiesRef.current;
    const index = before.findIndex((s) => s.id === id);
    const removed = before[index];
    setStories((all) => all.filter((s) => s.id !== id));
    try {
      await storiesRepo.remove(id);
    } catch (error) {
      if (removed) {
        setStories((all) =>
          all.some((s) => s.id === id)
            ? all
            : [...all.slice(0, index), removed, ...all.slice(index)],
        );
      }
      throw error;
    }
    return before.filter((s) => s.id !== id).length;
  }, []);

  const reply = useCallback(
    (id: string, input: { body?: string; reaction?: StoryReaction }) =>
      storiesRepo.reply(id, input),
    [],
  );

  return { stories, status, retry, markSeen, remove, reply };
}

export type ViewersLoad = "loading" | "ready" | "error";

/**
 * The author's viewer list. The API sends a page of viewers; the count is the
 * story's view_count (author only) and the reactions are counted on the page
 * (shown as a floor, 12+, while more viewers than the page exist).
 */
export function useStoryViewers(
  storyId: string | null,
  viewCount?: number,
): {
  data: StoryViewers | null;
  status: ViewersLoad;
  retry: () => void;
} {
  const [page, setData] = useState<StoryViewerPage | null>(null);
  const [status, setStatus] = useState<ViewersLoad>("loading");
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    if (!storyId) return;
    let cancelled = false;
    storiesRepo.viewers(storyId).then(
      (v) => {
        if (cancelled) return;
        setData(v);
        setStatus("ready");
      },
      () => {
        if (!cancelled) setStatus("error");
      },
    );
    return () => {
      cancelled = true;
    };
  }, [storyId, attempt]);

  const retry = useCallback(() => {
    setStatus("loading");
    setAttempt((n) => n + 1);
  }, []);

  const reactions = page ? page.items.filter((v) => v.reaction).length : 0;
  const data = page
    ? {
        ...page,
        seen_count: viewCount ?? page.items.length,
        reaction_count: reactions,
        // Counted on the first page of viewers only: with more pages it is a floor.
        reaction_label: reactionLabel(reactions, Boolean(page.next_cursor)),
      }
    : null;
  return { data, status, retry };
}

/**
 * The reactions count as shown: the API sends no total, so while more viewers
 * than the first page exist the count is a floor ("12+").
 */
export function reactionLabel(counted: number, more: boolean): string {
  return `${counted}${more ? "+" : ""}`;
}
