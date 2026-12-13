"use client";

// The post-delete step on the web: once the API deletes a post it is announced
// here and every list holding it (feed, explore, profile grids) drops it.
import { useEffect, useRef } from "react";
import type { Post } from "@/models";

const bus = new EventTarget();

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
