"use client";

// The look a "Sent a look" message points at (DM3): the post, read once per id
// through the posts endpoint; null when it is gone. A block or unblock drops
// every read look and the mounted cards read theirs again, so a blocked
// designer's look leaves the chat at once (the server no longer serves it).
import { useEffect, useState } from "react";
import type { Post } from "@/models";
import { postsRepo } from "@/models/repositories/posts-repo";
import { onBlockChange, useOnBlockChange } from "./block-events";

const posts = new Map<string, Post | null>();
onBlockChange(() => posts.clear());

function read(id: string): Promise<Post | null> {
  if (posts.has(id)) return Promise.resolve(posts.get(id) ?? null);
  return postsRepo.get(id).then(
    (found) => {
      posts.set(id, found);
      return found;
    },
    () => {
      posts.set(id, null);
      return null;
    },
  );
}

export function useSharedPost(id: string): {
  post: Post | null;
  loading: boolean;
} {
  const [attempt, setAttempt] = useState(0);
  useOnBlockChange(() => setAttempt((n) => n + 1));
  const key = `${id}:${attempt}`;
  const [settled, setSettled] = useState<{
    key: string;
    post: Post | null;
  } | null>(() =>
    posts.has(id) ? { key, post: posts.get(id) ?? null } : null,
  );

  useEffect(() => {
    let cancelled = false;
    void read(id).then((post) => {
      if (!cancelled) setSettled({ key, post });
    });
    return () => {
      cancelled = true;
    };
  }, [id, key]);

  const post = settled?.key === key ? settled.post : undefined;
  return { post: post ?? null, loading: post === undefined };
}
