"use client";

// The model-tag step on the web: once the API saves the models tagged in a
// look, it is announced here and every screen holding that post updates its
// chips in place.
import { useEffect, useRef } from "react";
import type { Post } from "@/models/entities/post";

const bus = new EventTarget();

export interface ModelTagChange {
  postId: string;
  modelTags: NonNullable<Post["model_tags"]>;
}

export function announceModelTags(change: ModelTagChange): void {
  bus.dispatchEvent(new CustomEvent("model-tags", { detail: change }));
}

export function useOnModelTags(listener: (change: ModelTagChange) => void) {
  const ref = useRef(listener);
  useEffect(() => {
    ref.current = listener;
  });
  useEffect(() => {
    const handler = (event: Event) =>
      ref.current((event as CustomEvent<ModelTagChange>).detail);
    bus.addEventListener("model-tags", handler);
    return () => bus.removeEventListener("model-tags", handler);
  }, []);
}

/** The post as it reads once its tags are `change.modelTags`. */
export function withModelTags(post: Post, change: ModelTagChange): Post {
  return post.id === change.postId
    ? { ...post, model_tags: change.modelTags }
    : post;
}
