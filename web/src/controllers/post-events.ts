"use client";

// The post-delete step on the web: a deleted post is announced here and every
// list holding it (feed, explore, profile grids) drops it; a failed delete is
// announced as restored.
import { useEffect, useRef } from "react";
import type { Post } from "@/models";
import { runIntent } from "@/lib/optimistic";

const bus = new EventTarget();

/**
 * Deletes a post through the shared optimistic intent: it leaves every list at
 * once, and a failure puts it back and rejects. A second confirm while one is
 * out joins it, so the API sees one delete.
 */
export function deletePost(
  post: Post,
  send: () => Promise<unknown>,
): Promise<void> {
  return runIntent<boolean, boolean>({
    key: `delete:${post.id}`,
    desired: true,
    read: () => false,
    wireOf: (deleted) => deleted,
    project: (_confirmed, want) => want,
    apply: (deleted) => {
      if (deleted) announcePostDeleted(post.id);
      else announcePostRestored(post);
    },
    send: async () => {
      await send();
    },
  }).then(() => {
    bus.dispatchEvent(new CustomEvent("post-delete-settled"));
  });
}

/** The API confirmed a delete: counts that shown the post read again. */
export function useOnPostDeleteSettled(listener: () => void) {
  const ref = useRef(listener);
  useEffect(() => {
    ref.current = listener;
  });
  useEffect(() => {
    const handler = () => ref.current();
    bus.addEventListener("post-delete-settled", handler);
    return () => bus.removeEventListener("post-delete-settled", handler);
  }, []);
}

export function announcePostDeleted(postId: string): void {
  bus.dispatchEvent(new CustomEvent("post-deleted", { detail: postId }));
}

export function useOnPostDeleted(listener: (postId: string) => void) {
  const ref = useRef(listener);
  useEffect(() => {
    ref.current = listener;
  });
  useEffect(() => {
    const handler = (event: Event) =>
      ref.current((event as CustomEvent<string>).detail);
    bus.addEventListener("post-deleted", handler);
    return () => bus.removeEventListener("post-deleted", handler);
  }, []);
}

function announcePostRestored(post: Post): void {
  bus.dispatchEvent(new CustomEvent("post-restored", { detail: post }));
}

/** A delete that failed: lists that dropped the post read again to bring it back. */
export function useOnPostRestored(listener: (post: Post) => void) {
  const ref = useRef(listener);
  useEffect(() => {
    ref.current = listener;
  });
  useEffect(() => {
    const handler = (event: Event) =>
      ref.current((event as CustomEvent<Post>).detail);
    bus.addEventListener("post-restored", handler);
    return () => bus.removeEventListener("post-restored", handler);
  }, []);
}

export function announcePostEdited(post: Post): void {
  bus.dispatchEvent(new CustomEvent("post-edited", { detail: post }));
}

/** An author's edit (caption, price, turnaround) reaches every list holding the post. */
export function useOnPostEdited(listener: (post: Post) => void) {
  const ref = useRef(listener);
  useEffect(() => {
    ref.current = listener;
  });
  useEffect(() => {
    const handler = (event: Event) =>
      ref.current((event as CustomEvent<Post>).detail);
    bus.addEventListener("post-edited", handler);
    return () => bus.removeEventListener("post-edited", handler);
  }, []);
}

/** The edited fields laid over a post another list still holds. */
export function withEdit(post: Post, edited: Post): Post {
  if (post.id !== edited.id) return post;
  return {
    ...post,
    caption: edited.caption,
    base_price_cents: edited.base_price_cents,
    currency: edited.currency,
    turnaround_days: edited.turnaround_days,
  };
}
