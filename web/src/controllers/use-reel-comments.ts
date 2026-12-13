"use client";

// Reel comments controller: the thread of one Reel, optimistic post and
// reply (MI-18), comment likes, and the loading, empty and error states of
// the panel. Views render from it and never fetch.
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import type { ReelComment } from "@/models/entities/reel";
import { runIntent } from "@/lib/optimistic";
import { reelsRepo } from "@/models/repositories/reels-repo";
import { useOnBlockChange } from "./block-events";

export interface CommentAuthorSeed {
  id: string;
  username: string;
  avatar_url: string | null;
}

export type CommentStatus = "loading" | "ready" | "error";

export interface CommentThread {
  comment: ReelComment;
  replies: ReelComment[];
}

export const COMMENT_MAX = 500;

export function useReelComments(
  reelId: string | null,
  me: CommentAuthorSeed | null,
  onCountChange?: (reelId: string, delta: number) => void,
) {
  const [items, setItems] = useState<ReelComment[]>([]);
  const [status, setStatus] = useState<CommentStatus>("loading");
  const [cursor, setCursor] = useState<string | null>(null);
  const [more, setMore] = useState<"idle" | "loading" | "failed">("idle");
  const moreBusy = useRef(false);
  const [posting, setPosting] = useState<Set<string>>(new Set());
  const [sendFailed, setSendFailed] = useState(false);
  const failedDraft = useRef<{ body: string; parentId: string | null } | null>(
    null,
  );
  const [boundId, setBoundId] = useState(reelId);
  const requestRef = useRef(0);
  const seq = useRef(0);

  if (boundId !== reelId) {
    setBoundId(reelId);
    setItems([]);
    setStatus("loading");
    setCursor(null);
    setMore("idle");
    setSendFailed(false);
  }

  const load = useCallback(() => {
    if (!reelId) return Promise.resolve();
    const token = ++requestRef.current;
    return reelsRepo.comments(reelId).then(
      (page) => {
        if (token !== requestRef.current) return;
        setItems(page.items);
        setCursor(page.next_cursor);
        setStatus("ready");
      },
      () => {
        if (token !== requestRef.current) return;
        setStatus("error");
      },
    );
  }, [reelId]);

  useEffect(() => {
    void load();
  }, [load]);

  const retry = useCallback(() => {
    setStatus("loading");
    void load();
  }, [load]);

  // The post-block step: the blocked person's comments leave at once.
  useOnBlockChange(() => void load());

  const loadMore = useCallback(() => {
    if (!reelId || !cursor || moreBusy.current) return;
    moreBusy.current = true;
    setMore("loading");
    void reelsRepo.comments(reelId, cursor).then(
      (page) => {
        moreBusy.current = false;
        setItems((prev) => [
          ...prev,
          ...page.items.filter((c) => !prev.some((p) => p.id === c.id)),
        ]);
        setCursor(page.next_cursor ?? null);
        setMore("idle");
      },
      () => {
        moreBusy.current = false;
        setMore("failed");
      },
    );
  }, [reelId, cursor]);

  const send = useCallback(
    async (body: string, parentId: string | null): Promise<boolean> => {
      const text = body.trim();
      if (!reelId || !me || !text || text.length > COMMENT_MAX) return false;
      const tempId = `tmp-${++seq.current}`;
      const temp: ReelComment = {
        id: tempId,
        post_id: reelId,
        parent_id: parentId,
        author: me,
        body: text,
        like_count: 0,
        liked: false,
        hidden_by_moderation: false,
        created_at: new Date().toISOString(),
      };
      setSendFailed(false);
      failedDraft.current = null;
      setItems((prev) => [...prev, temp]);
      setPosting((prev) => new Set(prev).add(tempId));
      try {
        const saved = await reelsRepo.addComment(reelId, text, parentId);
        setItems((prev) => prev.map((c) => (c.id === tempId ? saved : c)));
        onCountChange?.(reelId, 1);
        return true;
      } catch {
        setItems((prev) => prev.filter((c) => c.id !== tempId));
        failedDraft.current = { body: text, parentId };
        setSendFailed(true);
        return false;
      } finally {
        setPosting((prev) => {
          const next = new Set(prev);
          next.delete(tempId);
          return next;
        });
      }
    },
    [reelId, me, onCountChange],
  );

  /** Sends the comment that failed again, as it was written. */
  const retrySend = useCallback(async (): Promise<boolean> => {
    const draft = failedDraft.current;
    if (!draft) return false;
    return send(draft.body, draft.parentId);
  }, [send]);

  const toggleLike = useCallback(
    (commentId: string) => {
      const current = items.find((c) => c.id === commentId);
      if (!current || current.id.startsWith("tmp-")) return;
      const set = (liked: boolean, count: number) =>
        setItems((prev) =>
          prev.map((c) =>
            c.id === commentId ? { ...c, liked, like_count: count } : c,
          ),
        );
      void runIntent<
        { on: boolean; count: number },
        boolean,
        number | undefined
      >({
        key: `comment-like:${commentId}`,
        desired: !current.liked,
        read: () => ({ on: current.liked, count: current.like_count }),
        wireOf: (state) => state.on,
        project: (confirmed, want) =>
          want === confirmed.on
            ? confirmed
            : {
                on: want,
                count: Math.max(0, confirmed.count + (want ? 1 : -1)),
              },
        apply: (state) => set(state.on, state.count),
        send: async (want) => {
          const answer = await (want
            ? reelsRepo.likeComment(commentId)
            : reelsRepo.unlikeComment(commentId));
          return typeof answer?.like_count === "number"
            ? answer.like_count
            : undefined;
        },
        reconcile: (count, projected) =>
          count === undefined ? projected : { ...projected, count },
      }).catch(() => undefined);
    },
    [items],
  );

  /** Deletes a comment with its replies at once; a refusal puts them back. */
  const remove = useCallback(
    async (commentId: string): Promise<boolean> => {
      if (!reelId || commentId.startsWith("tmp-")) return false;
      const gone = items.filter(
        (c) => c.id === commentId || c.parent_id === commentId,
      );
      if (gone.length === 0) return false;
      const ids = new Set(gone.map((c) => c.id));
      setItems((prev) => prev.filter((c) => !ids.has(c.id)));
      onCountChange?.(reelId, -gone.length);
      try {
        await reelsRepo.deleteComment(commentId);
        return true;
      } catch {
        setItems((prev) => [...prev, ...gone]);
        onCountChange?.(reelId, gone.length);
        return false;
      }
    },
    [reelId, items, onCountChange],
  );

  const threads = useMemo<CommentThread[]>(() => {
    const byId = new Map(items.map((c) => [c.id, c]));
    const rootOf = (c: ReelComment): string => {
      let cur = c;
      const seen = new Set<string>();
      while (cur.parent_id && byId.has(cur.parent_id) && !seen.has(cur.id)) {
        seen.add(cur.id);
        cur = byId.get(cur.parent_id)!;
      }
      return cur.id;
    };
    const tops = items.filter((c) => !c.parent_id || !byId.has(c.parent_id));
    return tops.map((comment) => ({
      comment,
      replies: items.filter(
        (c) => c.id !== comment.id && rootOf(c) === comment.id,
      ),
    }));
  }, [items]);

  return {
    status,
    threads,
    empty: status === "ready" && items.length === 0,
    hasMore: cursor !== null,
    loadingMore: more === "loading",
    loadMoreFailed: more === "failed",
    posting,
    sendFailed,
    retry,
    loadMore,
    send,
    retrySend,
    toggleLike,
    remove,
  };
}
