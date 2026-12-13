"use client";

// Post-detail controller: powers the post dialog, the /p/{id} permalink and
// the phone post page: the post, optimistic like, save and repost (MI-18),
// the counted share and the comment count the thread keeps in step. The
// thread itself is use-reel-comments (one endpoint for posts and Reels).
import { useCallback, useEffect, useMemo, useState } from "react";
import type { Post, ReportReason } from "@/models";
import { ApiError } from "@/lib/api";
import {
  engagementStore,
  seedEngagement,
  setEngagement,
  useStoreItems,
  withEngagement,
} from "@/lib/optimistic";
import { moderationRepo } from "@/models/repositories/moderation-repo";
import { postsRepo } from "@/models/repositories/posts-repo";
import { useOnBlockChange } from "./block-events";
import { useOnPostEdited, withEdit } from "./post-events";
import { useOnModelTags, withModelTags } from "./model-tag-events";

export function usePost(id: string | null) {
  const [fetched, setPost] = useState<Post | null>(null);
  const local = useStoreItems(engagementStore);
  const post = useMemo(
    () => (fetched ? withEngagement(fetched, local) : null),
    [fetched, local],
  );
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [notFound, setNotFound] = useState(false);

  // Consumers mount one instance per post id (dialog keyed by id, permalink
  // route): loading starts true and only promise callbacks set state
  // (react-hooks/set-state-in-effect).
  const load = useCallback(() => {
    if (!id) return Promise.resolve();
    return postsRepo.get(id).then(
      (loaded) => {
        seedEngagement([loaded]);
        setPost(loaded);
        setError(null);
        setNotFound(false);
        setLoading(false);
      },
      (e: unknown) => {
        setNotFound(e instanceof ApiError && e.status === 404);
        setError(e instanceof Error ? e.message : "Failed to load post");
        setLoading(false);
      },
    );
  }, [id]);

  useEffect(() => {
    void load();
  }, [load]);

  /** Event-handler retry: shows the skeleton again, then refetches. */
  const retry = useCallback(() => {
    setLoading(true);
    setError(null);
    setNotFound(false);
    void load();
  }, [load]);

  // The post-block step: a blocked author's look reads as unavailable.
  useOnBlockChange(() => void load());
  useOnModelTags((change) =>
    setPost((p) => (p ? withModelTags(p, change) : p)),
  );
  useOnPostEdited((edited) => setPost((p) => (p ? withEdit(p, edited) : p)));

  /** Optimistic like (MI-1/2 + MI-18 rollback). */
  const toggleLike = useCallback(async () => {
    if (!post) return;
    await setEngagement(
      "like",
      post,
      !post.liked,
      (on) => (on ? postsRepo.like(post.id) : postsRepo.unlike(post.id)),
      () => new Error("like_failed"),
    );
  }, [post]);

  /** Optimistic save (MI-3 + MI-18 rollback). */
  const toggleSave = useCallback(async () => {
    if (!post) return;
    await setEngagement(
      "save",
      post,
      !post.saved,
      (on) => (on ? postsRepo.save(post.id) : postsRepo.unsave(post.id)),
      () => new Error("save_failed"),
    );
  }, [post]);

  /** Optimistic repost (C43 + MI-18 rollback). */
  const toggleRepost = useCallback(async () => {
    if (!post) return;
    await setEngagement(
      "repost",
      post,
      !post.reposted,
      async (on) =>
        (await (on ? postsRepo.repost(post.id) : postsRepo.unrepost(post.id)))
          .repost_count,
      () => new Error("repost_failed"),
    );
  }, [post]);

  /** Counts one share (the link was copied or sent). */
  const share = useCallback(async () => {
    if (!id) return;
    const answer = await postsRepo.share(id);
    setPost((p) => (p ? { ...p, share_count: answer.share_count } : p));
  }, [id]);

  /** The thread posted or failed a comment: keep the header count in step. */
  const bumpComments = useCallback((delta: number) => {
    setPost((p) =>
      p ? { ...p, comment_count: Math.max(0, p.comment_count + delta) } : p,
    );
  }, []);

  /** Report post (SOC-009) — PostCard ⋯ overflow. */
  const report = useCallback(
    async (reason: ReportReason, detail?: string) => {
      if (!id) return;
      await moderationRepo.fileReport("post", id, reason, detail);
    },
    [id],
  );

  return {
    post,
    loading,
    error,
    /** The API answered 404: the post is gone, private or hidden from this viewer. */
    notFound,
    retry,
    toggleLike,
    toggleSave,
    toggleRepost,
    share,
    bumpComments,
    report,
  };
}
