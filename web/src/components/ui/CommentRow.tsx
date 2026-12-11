"use client";

// CommentRow — design.md §8.2b: avatar 32 + username → author profile +
// text + timestamp + like heart · state default / liked /
// posting-optimistic (MI-18) / reply-indent. Entity-navigation rule
// (Decided 2026-07-22): consumers pass authorHref so the avatar and
// username are real links; gallery renders omit it.
import { Pressable } from "./Pressable";
import clsx from "clsx";
import Link from "next/link";
import { Heart } from "@/components/icons";
import type { Comment } from "@/models";
import { formatAgo } from "@/lib/format";
import { Avatar } from "./Avatar";
import { RoleBadges } from "./VerifiedBadge";
import { useT } from "@/i18n/I18nProvider";

export interface CommentRowProps {
  comment: Comment;
  /** Author-profile href — renders avatar + username as the profile link. */
  authorHref?: string;
  /** MI-18: renders dimmed while the optimistic post is in flight. */
  posting?: boolean;
  replyIndent?: boolean;
  onToggleLike?: () => void;
  onReply?: () => void;
  className?: string;
}

export function CommentRow({
  comment,
  authorHref,
  posting = false,
  replyIndent = false,
  onToggleLike,
  onReply,
  className,
}: CommentRowProps) {
  const t = useT();
  return (
    <div
      data-posting={posting || undefined}
      data-liked={comment.liked || undefined}
      className={clsx(
        "flex items-start gap-3 py-2",
        replyIndent && "ps-11",
        posting && "opacity-50",
        className,
      )}
    >
      {authorHref ? (
        <Link
          href={authorHref}
          aria-label={t("{username}'s profile", {
            username: comment.author.username,
          })}
          data-testid="comment-author-avatar"
          className="shrink-0"
        >
          <Avatar
            size={32}
            name={comment.author.username}
            src={comment.author.avatar_url}
          />
        </Link>
      ) : (
        <Avatar
          size={32}
          name={comment.author.username}
          src={comment.author.avatar_url}
        />
      )}
      <div className="min-w-0 flex-1">
        {/* Figma master (92:1077): the comment text stays visible while
            posting; the meta line reads "Posting…" */}
        <p className="text-body text-text">
          {authorHref ? (
            <Link href={authorHref} className="font-semibold">
              {comment.author.username}
            </Link>
          ) : (
            <span className="font-semibold">{comment.author.username}</span>
          )}{" "}
          <RoleBadges person={comment.author} className="align-text-bottom" />{" "}
          {comment.body}
        </p>
        <div className="mt-1 flex items-center gap-4 text-micro text-text-2">
          {posting ? (
            <span>{t("Posting…")}</span>
          ) : (
            <>
              <time dateTime={comment.created_at}>
                {formatAgo(comment.created_at)}
              </time>
              {comment.like_count > 0 ? (
                <span className="tnum">
                  {comment.like_count} {t("likes")}
                </span>
              ) : null}
              {onReply ? (
                <Pressable
                  type="button"
                  onClick={onReply}
                  className="font-semibold"
                >
                  {t("Reply")}
                </Pressable>
              ) : null}
            </>
          )}
        </div>
      </div>
      <Pressable
        type="button"
        aria-label={comment.liked ? t("Unlike comment") : t("Like comment")}
        aria-pressed={comment.liked}
        onClick={onToggleLike}
        disabled={posting}
        className="mt-1 shrink-0 text-text-2"
      >
        <Heart
          size={14}
          filled={comment.liked}
          className={comment.liked ? "text-like" : undefined}
        />
      </Pressable>
    </div>
  );
}
