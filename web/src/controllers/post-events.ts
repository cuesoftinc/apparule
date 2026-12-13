"use client";

// The post-delete step on the web: once the API deletes a post it is announced
// here and every list holding it (feed, explore, profile grids) drops it.
import { useEffect, useRef } from "react";
import type { Post } from "@/models";
import { createItemStore, runIntent, useStoreItems } from "@/lib/optimistic";

const bus = new EventTarget();

const deletingStore = createItemStore<{ deleting: boolean }>();

/**
 * Deletes a post through the shared optimistic intent. A delete cannot be
 * taken back, so the post stays on every list, marked pending, until the API
 * confirms; a failure restores it and rejects. A second confirm while one is
 * out joins it, so the API sees one delete.
 */
export function deletePost(
  postId: string,
  send: () => Promise<unknown>,
): Promise<void> {
  return runIntent<boolean, boolean>({
    key: `delete:${postId}`,
    desired: true,
    read: () => false,
    wireOf: (deleting) => deleting,
    project: (_confirmed, want) => want,
    apply: (deleting) => deletingStore.patch(postId, { deleting }),
    send: async () => {
      await send();
    },
  });
}

/** True while this post's delete is out; it reads the same on every screen. */
export function useIsPostDeleting(postId: string | undefined): boolean {
  const items = useStoreItems(deletingStore);
  return postId !== undefined && items.get(postId)?.deleting === true;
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
