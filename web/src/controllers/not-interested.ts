"use client";

// Not interested: hide a post at once on every list, send the wish in the
// background and take it back on Undo. The wanted state is sent, never a
// toggle, and a failure restores the post (the same intent step as likes).
import { setNotInterested } from "@/lib/optimistic";
import { postsRepo } from "@/models/repositories/posts-repo";

export const hidePost = (postId: string): Promise<void> =>
  setNotInterested(postId, true, (on) =>
    on ? postsRepo.notInterested(postId) : postsRepo.undoNotInterested(postId),
  );

export const unhidePost = (postId: string): Promise<void> =>
  setNotInterested(postId, false, (on) =>
    on ? postsRepo.notInterested(postId) : postsRepo.undoNotInterested(postId),
  );
