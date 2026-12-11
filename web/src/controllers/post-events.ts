"use client";

// The post-delete step on the web: once the API deletes a post it is announced
// here and every list holding it (feed, explore, profile grids) drops it.
import { useEffect, useRef } from "react";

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
