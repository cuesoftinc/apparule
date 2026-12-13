"use client";

// PostDialog — Figma "Post Dialog": a centred 1080 × 780 card over the dim
// beside the rail, media left and the detail pane right (PostDetailView); on
// a tablet (744 to 1023) one column the content column's width, scrolling
// inside; a full-height page on a phone. Escape and Close dismiss it; focus returns to the opener.
import { useEffect, useRef, useState } from "react";
import { Sheet } from "@/components/ui/Sheet";
import type { Post } from "@/models";
import { PostOptionsSheet } from "../feed/PostOptionsSheet";
import { PostDetailView } from "./PostDetailView";
import { useT } from "@/i18n/I18nProvider";

export interface PostDialogProps {
  postId: string | null;
  onOpenChange: (open: boolean) => void;
  onRequest?: (post: Post) => void;
  onOverflow?: (post: Post) => void;
}

/**
 * While a post is open its address is /p/{id}, as on Instagram's web; Back
 * closes the post and lands on the screen it was opened from.
 */
function usePostAddress(postId: string | null, close: () => void) {
  const closeRef = useRef(close);
  useEffect(() => {
    closeRef.current = close;
  });
  useEffect(() => {
    if (!postId) return;
    const path = `/p/${postId}`;
    let pushed = false;
    const timer = setTimeout(() => {
      window.history.pushState(window.history.state, "", path);
      pushed = true;
    }, 0);
    const onPop = () => {
      if (!pushed) return;
      pushed = false;
      closeRef.current();
    };
    window.addEventListener("popstate", onPop);
    return () => {
      clearTimeout(timer);
      window.removeEventListener("popstate", onPop);
      if (pushed && window.location.pathname === path) window.history.back();
    };
  }, [postId]);
}

export function PostDialog({
  postId,
  onOpenChange,
  onRequest,
  onOverflow,
}: PostDialogProps) {
  const t = useT();
  usePostAddress(postId, () => onOpenChange(false));
  // A screen without its own options sheet gets the dialog's: the header's
  // More options reaches Edit Tags, Copy Link and Report from every grid.
  const [optionsPost, setOptionsPost] = useState<Post | null>(null);
  return (
    <Sheet
      open={postId !== null}
      onOpenChange={onOpenChange}
      title={t("Post details")}
      centered
      headless
      bare
      fullOnPhone
      size="post"
      testId="post-dialog"
    >
      {postId ? (
        <PostDetailView
          key={postId}
          postId={postId}
          variant="dialog"
          onClose={() => onOpenChange(false)}
          onRequest={onRequest}
          onOverflow={onOverflow ?? setOptionsPost}
        />
      ) : null}
      {onOverflow ? null : (
        <PostOptionsSheet
          post={optionsPost}
          onOpenChange={(open) => {
            if (!open) setOptionsPost(null);
          }}
          onBlocked={() => {
            setOptionsPost(null);
            onOpenChange(false);
          }}
          onDeleted={() => onOpenChange(false)}
        />
      )}
    </Sheet>
  );
}
