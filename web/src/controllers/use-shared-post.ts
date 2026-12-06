"use client";

// The look a "Sent a look" message points at (DM3): the post, read once per id
// through the posts endpoint; null when it is gone.
import { useEffect, useState } from "react";
import type { Post } from "@/models";
import { postsRepo } from "@/models/repositories/posts-repo";

const posts = new Map<string, Post | null>();

export function useSharedPost(id: string): {
  post: Post | null;
  loading: boolean;
} {
  const [post, setPost] = useState<Post | null | undefined>(() =>
    posts.get(id),
  );

  useEffect(() => {
    if (posts.has(id)) return;
    let cancelled = false;
    postsRepo.get(id).then(
      (found) => {
        posts.set(id, found);
        if (!cancelled) setPost(found);
      },
      () => {
        posts.set(id, null);
        if (!cancelled) setPost(null);
      },
    );
    return () => {
      cancelled = true;
    };
  }, [id]);

  return { post: post ?? null, loading: post === undefined };
}
