"use client";

// PostDialog — Figma "Post Dialog": a centred 1080 × 780 card over the dim
// beside the rail, media left and the detail pane right (PostDetailView); on
// a tablet (744 to 1023) one column the content column's width, scrolling
// inside; a full-height page on a phone. Escape and Close dismiss it; focus returns to the opener.
import * as RadixDialog from "@radix-ui/react-dialog";
import { useEffect, useRef, useState } from "react";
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
  const returnFocusRef = useRef<HTMLElement | null>(null);
  usePostAddress(postId, () => onOpenChange(false));
  // A screen without its own options sheet gets the dialog's: the header's
  // More options reaches Edit Tags, Copy Link and Report from every grid.
  const [optionsPost, setOptionsPost] = useState<Post | null>(null);
  return (
    <RadixDialog.Root open={postId !== null} onOpenChange={onOpenChange}>
      <RadixDialog.Portal>
        <RadixDialog.Overlay className="fixed inset-0 z-40 bg-black/50 motion-reduce:animate-none" />
        <RadixDialog.Content
          aria-modal="true"
          aria-describedby={undefined}
          data-testid="post-dialog"
          onOpenAutoFocus={() => {
            returnFocusRef.current =
              document.activeElement instanceof HTMLElement
                ? document.activeElement
                : null;
          }}
          onCloseAutoFocus={(event) => {
            event.preventDefault();
            const opener = returnFocusRef.current;
            returnFocusRef.current = null;
            if (opener?.isConnected) opener.focus();
          }}
          className="fixed inset-0 z-40 overflow-y-auto outline-none bg-bg-elev md:inset-auto md:start-[calc(50%+var(--rail-half))] md:top-1/2 md:max-h-[calc(100dvh-64px)] lg:h-[min(780px,calc(100vh-88px))] lg:max-h-none md:w-[min(1080px,calc(100vw-136px))] md:-translate-x-1/2 md:rtl:translate-x-1/2 md:-translate-y-1/2 lg:overflow-hidden md:rounded-card md:shadow-lg"
        >
          <RadixDialog.Title className="sr-only">
            {t("Post details")}
          </RadixDialog.Title>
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
        </RadixDialog.Content>
      </RadixDialog.Portal>
    </RadixDialog.Root>
  );
}
