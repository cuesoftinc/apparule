"use client";

// PostCard ⋯ overflow — copy link (MI-9 share target /p/{id}) + report
// (SOC-009). Secondary flows live in sheets (design.md §3); Report Post opens
// the centred Report dialog of Figma Web 12.
import { useState } from "react";
import type { Post } from "@/models";
import { useAuth } from "@/auth/AuthContext";
import { MenuItem } from "@/components/ui/Popover";
import { Sheet } from "@/components/ui/Sheet";
import { ReportDialog } from "../safety/ReportDialog";
import { useToasts } from "../toast-context";
import { copyText } from "@/lib/copy-text";

export interface PostOptionsSheetProps {
  post: Post | null;
  onOpenChange: (open: boolean) => void;
  /** MI-9: the view flashes the card's gradient border on copy. */
  onCopied?: (postId: string) => void;
  /** Figma Share Look: Send in Message opens the Send To picker. */
  onSend?: (post: Post) => void;
  /**
   * The author was blocked from the report's Sent state; lists reload on
   * their own (block-events), a page that is only this post leaves.
   */
  onBlocked?: () => void;
}

export function PostOptionsSheet({
  post,
  onOpenChange,
  onCopied,
  onSend,
  onBlocked,
}: PostOptionsSheetProps) {
  const { showToast } = useToasts();
  const { account } = useAuth();
  const [reportPost, setReportPost] = useState<Post | null>(null);

  const copyLink = async () => {
    if (!post) return;
    const url = `${window.location.origin}/p/${post.id}`;
    try {
      await copyText(url);
    } catch {
      // clipboard unavailable — still surface the link via toast
    }
    showToast({ kind: "neutral", message: "Link copied" });
    onCopied?.(post.id);
    onOpenChange(false);
  };

  const own = reportPost?.designer.username === account?.username;
  // A person never sees Report on their own post.
  const canReport =
    post !== null && post.designer.username !== account?.username;

  return (
    <>
      <Sheet
        open={post !== null}
        onOpenChange={onOpenChange}
        title="Post Options"
      >
        {/* role="menu": MenuItem renders role="menuitem", which ARIA
            requires to be owned by a menu container (system QA a11y fix). */}
        <div role="menu" aria-label="Post options">
          {onSend ? (
            <MenuItem
              label="Send in Message"
              onSelect={() => {
                onOpenChange(false);
                onSend(post!);
              }}
            />
          ) : null}
          <MenuItem label="Copy Link" onSelect={() => void copyLink()} />
          {canReport ? (
            <MenuItem
              label="Report Post"
              destructive
              onSelect={() => {
                setReportPost(post);
                onOpenChange(false);
              }}
            />
          ) : null}
        </div>
      </Sheet>
      {reportPost ? (
        <ReportDialog
          open
          onOpenChange={(open) => {
            if (!open) setReportPost(null);
          }}
          subject={{ kind: "post", id: reportPost.id }}
          onBlocked={onBlocked}
          blockTarget={
            own
              ? null
              : {
                  username: reportPost.designer.username,
                  name: reportPost.designer.display_name,
                  location: reportPost.designer.city,
                  avatarUrl: reportPost.designer.avatar_url,
                }
          }
        />
      ) : null}
    </>
  );
}
