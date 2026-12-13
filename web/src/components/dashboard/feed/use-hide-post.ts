"use client";

// Not Interested from a post's options: the post leaves the list at once and
// an Undo toast brings it back.
import { useCallback } from "react";
import { hidePost, unhidePost } from "@/controllers/not-interested";
import { N_ } from "@/i18n/marker";
import { useToasts } from "../toast-context";

export function useHidePost(): (postId: string) => void {
  const { showToast } = useToasts();
  return useCallback(
    (postId: string) => {
      void hidePost(postId).catch(() =>
        showToast({ kind: "error", message: N_("Couldn't hide this post") }),
      );
      showToast({
        kind: "neutral",
        message: N_("Post hidden. You'll see fewer like it."),
        action: {
          label: N_("Undo"),
          onClick: () =>
            void unhidePost(postId).catch(() =>
              showToast({
                kind: "error",
                message: N_("Couldn't bring this post back"),
              }),
            ),
        },
      });
    },
    [showToast],
  );
}
