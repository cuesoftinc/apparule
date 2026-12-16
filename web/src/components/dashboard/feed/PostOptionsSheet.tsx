"use client";

// PostCard ⋯ overflow — copy link (MI-9 share target /p/{id}) + report
// (SOC-009). Secondary flows live in sheets (design.md §3); Report Post opens
// the centred Report dialog of Figma Web 12.
import { useEffect, useMemo, useState } from "react";
import type { Post } from "@/models";
import { useAuth } from "@/auth/AuthContext";
import * as RadixPopover from "@radix-ui/react-popover";
import { MenuItem } from "@/components/ui/Popover";
import { useMediaQuery } from "@/components/reels/use-media-query";
import { Sheet } from "@/components/ui/Sheet";
import { TagModelsDialog } from "@/components/models/TagModelsDialog";
import { announceModelTags } from "@/controllers/model-tag-events";
import type { ModelSummary } from "@/models/entities/modelling";
import { modelTagsRepo } from "@/models/repositories/models-repo";
import { profilesRepo } from "@/models/repositories/profiles-repo";
import { postsRepo } from "@/models/repositories/posts-repo";
import { liveRepo } from "@/models/repositories/live-repo";
import { setFollow, followStore, useStoreItems } from "@/lib/optimistic";
import {
  UnfollowConfirmSheet,
  type UnfollowTarget,
} from "../UnfollowConfirmSheet";
import { ReportDialog } from "../safety/ReportDialog";
import { DeletePostDialog } from "./DeletePostDialog";
import { EditPostDialog } from "./EditPostDialog";
import { useToasts } from "../toast-context";
import { copyText } from "@/lib/copy-text";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { siteUrl } from "@/lib/site";

/** A tagged person as the picker lists them (the post carries no headline or city). */
export function summaryOfTag(
  tag: NonNullable<Post["model_tags"]>[number],
): ModelSummary {
  return {
    person: {
      id: tag.id,
      username: tag.username,
      display_name: tag.display_name,
      avatar_url: tag.avatar_url,
      is_designer: tag.is_designer,
    },
    headline: "",
    city: null,
    height_cm: null,
    bookable: true,
    cover_url: null,
  };
}

export interface PostOptionsSheetProps {
  post: Post | null;
  /** The control that opened it: from 744 the menu opens beside it, not centred. */
  anchor?: HTMLElement | null;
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
  /** The author deleted the post; a page that is only this post leaves. */
  onDeleted?: (post: Post) => void;
  /** Lists that can drop a post (the feed, Explore) offer Not Interested. */
  onNotInterested?: (post: Post) => void;
}

export function PostOptionsSheet({
  post,
  anchor = null,
  onOpenChange,
  onCopied,
  onSend,
  onBlocked,
  onDeleted,
  onNotInterested,
}: PostOptionsSheetProps) {
  const t = useT();
  const { showToast } = useToasts();
  const { account } = useAuth();
  const wide = useMediaQuery("(min-width: 744px)");
  const anchorRef = useMemo(() => ({ current: anchor }), [anchor]);
  const [reportPost, setReportPost] = useState<Post | null>(null);
  const [tagPost, setTagPost] = useState<Post | null>(null);
  const [deletePost, setDeletePost] = useState<Post | null>(null);
  const [editPost, setEditPost] = useState<Post | null>(null);
  // The host's Hide Replay, kept here until the page reads the post again.
  const [hiddenNow, setHiddenNow] = useState<Record<string, boolean>>({});

  const [unfollowTarget, setUnfollowTarget] = useState<UnfollowTarget | null>(
    null,
  );
  const follows = useStoreItems(followStore);
  const authorName = post?.designer.username ?? null;
  const ownPost = authorName !== null && authorName === account?.username;
  useEffect(() => {
    if (!authorName || ownPost || !account) return;
    let live = true;
    void profilesRepo.get(authorName).then(
      (p) => {
        if (live && p.kind === "designer") {
          followStore.seed(authorName, { viewer_follows: p.viewer_follows });
        }
      },
      () => undefined,
    );
    return () => {
      live = false;
    };
  }, [authorName, ownPost, account]);
  const followed =
    authorName !== null && follows.get(authorName)?.viewer_follows === true;

  const saveTags = async (target: Post, picked: ModelSummary[]) => {
    try {
      const saved = await modelTagsRepo.set(
        target.id,
        picked.map((m) => m.person.username),
      );
      announceModelTags({ postId: target.id, modelTags: saved.model_tags });
      showToast({ kind: "success", message: N_("Tags updated") });
    } catch {
      showToast({ kind: "error", message: N_("Couldn't update the tags") });
    }
  };

  const copyLink = async () => {
    if (!post) return;
    const url = `${siteUrl()}/p/${post.id}`;
    try {
      await copyText(url);
    } catch {
      // clipboard unavailable — still surface the link via toast
    }
    showToast({ kind: "neutral", message: N_("Link copied") });
    onCopied?.(post.id);
    onOpenChange(false);
  };

  const own = reportPost?.designer.username === account?.username;
  // A person never sees Report on their own post.
  const canReport =
    post !== null && post.designer.username !== account?.username;
  const canEditTags =
    post !== null &&
    account != null &&
    post.designer.username === account.username;
  // Edit Tags and Delete are the author's; the same test gates both.
  const canDelete = canEditTags;

  // role="menu": MenuItem renders role="menuitem", which ARIA requires to be
  // owned by a menu container (system QA a11y fix).
  const menu = (
    <div role="menu" aria-label={t("Post options")}>
      {onSend ? (
        <MenuItem
          label={t("Send in Message")}
          onSelect={() => {
            onOpenChange(false);
            onSend(post!);
          }}
        />
      ) : null}
      {canEditTags ? (
        <MenuItem
          label={t("Edit Post")}
          onSelect={() => {
            setEditPost(post);
            onOpenChange(false);
          }}
        />
      ) : null}
      {canEditTags ? (
        <MenuItem
          label={t("Tag Models")}
          onSelect={() => {
            setTagPost(post);
            onOpenChange(false);
          }}
        />
      ) : null}
      {followed && post && !ownPost ? (
        <MenuItem
          label={t("Unfollow")}
          onSelect={() => {
            const username = post.designer.username;
            setUnfollowTarget({
              username,
              unfollow: () =>
                setFollow(
                  username,
                  { viewer_follows: true },
                  false,
                  () => postsRepo.unfollow(username),
                  () => new Error("follow_failed"),
                ).catch(() =>
                  showToast({
                    kind: "error",
                    message: N_("Couldn't unfollow"),
                  }),
                ),
            });
            onOpenChange(false);
          }}
        />
      ) : null}
      {canDelete && post?.kind === "replay" ? (
        <MenuItem
          label={
            (hiddenNow[post.id] ?? post.host_hidden)
              ? t("Show Replay")
              : t("Hide Replay")
          }
          onSelect={() => {
            const hidden = !(hiddenNow[post.id] ?? post.host_hidden ?? false);
            onOpenChange(false);
            liveRepo.setReplayHidden(post.id, hidden).then(
              () => {
                setHiddenNow((s) => ({ ...s, [post.id]: hidden }));
                showToast({
                  kind: "success",
                  message: hidden ? N_("Replay hidden") : N_("Replay shown"),
                });
              },
              () =>
                showToast({
                  kind: "error",
                  message: N_("Couldn't change the replay"),
                }),
            );
          }}
        />
      ) : null}
      <MenuItem label={t("Copy Link")} onSelect={() => void copyLink()} />
      {canReport && onNotInterested && post ? (
        <MenuItem
          label={t("Not Interested")}
          onSelect={() => {
            onOpenChange(false);
            onNotInterested(post);
          }}
        />
      ) : null}
      {canReport ? (
        <MenuItem
          label={t("Report Post")}
          destructive
          onSelect={() => {
            setReportPost(post);
            onOpenChange(false);
          }}
        />
      ) : null}
      {canDelete ? (
        <MenuItem
          label={t("Delete Post")}
          destructive
          onSelect={() => {
            setDeletePost(post);
            onOpenChange(false);
          }}
        />
      ) : null}
    </div>
  );
  const beside = wide && anchor !== null;

  return (
    <>
      {beside ? (
        <RadixPopover.Root open={post !== null} onOpenChange={onOpenChange}>
          <RadixPopover.Anchor virtualRef={anchorRef} />
          <RadixPopover.Portal>
            <RadixPopover.Content
              side="bottom"
              align="end"
              sideOffset={4}
              collisionPadding={12}
              onCloseAutoFocus={(event) => {
                event.preventDefault();
                if (anchor.isConnected) anchor.focus();
              }}
              aria-label={t("Post Options")}
              className="z-40 w-[min(240px,calc(100vw-24px))] overflow-hidden rounded-2xl border border-border bg-bg-elev py-1 shadow-lg outline-none"
            >
              {menu}
            </RadixPopover.Content>
          </RadixPopover.Portal>
        </RadixPopover.Root>
      ) : (
        <Sheet
          open={post !== null}
          onOpenChange={onOpenChange}
          title={t("Post Options")}
          size="compact"
        >
          {menu}
        </Sheet>
      )}
      <UnfollowConfirmSheet
        target={unfollowTarget}
        onOpenChange={(open) => {
          if (!open) setUnfollowTarget(null);
        }}
      />
      <EditPostDialog
        post={editPost}
        onOpenChange={(open) => {
          if (!open) setEditPost(null);
        }}
      />
      <DeletePostDialog
        post={deletePost}
        onOpenChange={(open) => {
          if (!open) setDeletePost(null);
        }}
        onDeleted={onDeleted}
      />
      <TagModelsDialog
        open={tagPost !== null}
        onOpenChange={(open) => {
          if (!open) setTagPost(null);
        }}
        value={(tagPost?.model_tags ?? []).map(summaryOfTag)}
        onDone={(picked) => tagPost && void saveTags(tagPost, picked)}
      />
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
