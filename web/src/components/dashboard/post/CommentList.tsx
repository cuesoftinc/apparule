"use client";

// CommentList — Figma "Comments Sheet State" list: a centred Comments title,
// threaded rows (Author tag, @mention colour, Reply, like with count; a reply
// indents 56 px), and the loading, empty and error states. Renders inside the
// scroll area its parent owns.
import { Pressable } from "@/components/ui/Pressable";
import { useState } from "react";
import clsx from "clsx";
import Link from "next/link";
import { CircleAlert, Heart, MessageCircle } from "@/components/icons";
import { Avatar } from "@/components/ui/Avatar";
import { RoleBadges } from "@/components/ui/VerifiedBadge";
import { Button } from "@/components/ui/Button";
import { PagedFooter } from "@/components/ui/PagedFooter";
import { formatAgo, formatCount } from "@/lib/format";
import type {
  CommentStatus,
  CommentThread,
} from "@/controllers/use-reel-comments";
import type { ReelComment } from "@/models/entities/reel";
import { ReportDialog } from "../safety/ReportDialog";
import { useT } from "@/i18n/I18nProvider";
import { Bone } from "@/components/ui/Skeleton";

function Body({ text }: { text: string }) {
  const parts = text.split(/(@[\w.]+)/g);
  return (
    <p className="whitespace-pre-wrap break-words text-body text-text">
      {parts.map((part, i) =>
        part.startsWith("@") ? (
          <span key={i} className="text-accent-text">
            {part}
          </span>
        ) : (
          part
        ),
      )}
    </p>
  );
}

interface RowProps {
  comment: ReelComment;
  isAuthor: boolean;
  reply: boolean;
  posting: boolean;
  onLike: () => void;
  onReply: () => void;
  /** Reports the comment; absent on the viewer's own. */
  onReport?: () => void;
  /** Deletes the comment; present for its author and the post's designer. */
  onDelete?: () => void;
}

function Row({
  comment,
  isAuthor,
  reply,
  posting,
  onLike,
  onReply,
  onReport,
  onDelete,
}: RowProps) {
  const t = useT();
  const profile = `/dashboard/${comment.author.username}`;
  return (
    <li
      data-testid="post-comment"
      data-posting={posting || undefined}
      className={clsx(
        "flex list-none items-start gap-2 py-1 pe-2.5",
        reply ? "ps-14" : "ps-3",
        posting && "opacity-50",
      )}
    >
      <Link
        href={profile}
        aria-label={t("{username}'s profile", {
          username: comment.author.username,
        })}
        className="grid size-11 shrink-0 place-items-center rounded-pill"
      >
        <Avatar
          size={32}
          ring="gray"
          name={comment.author.username}
          src={comment.author.avatar_url}
        />
      </Link>
      <div className="flex min-w-0 flex-1 flex-col pt-2.5">
        <div className="flex items-center gap-1.5 text-micro">
          <Link
            href={profile}
            className="min-w-0 truncate font-display font-bold text-text"
          >
            {comment.author.username}
          </Link>
          <RoleBadges person={comment.author} />
          <span className="shrink-0 whitespace-nowrap text-text-2">
            {posting ? t("Posting…") : formatAgo(comment.created_at)}
          </span>
          {isAuthor ? (
            <span className="shrink-0 rounded-pill bg-accent-tint px-2 py-0.5 font-semibold text-text">
              {t("Author")}
            </span>
          ) : null}
        </div>
        <Body text={comment.body} />
        <div className="flex items-center gap-3">
          <Pressable
            type="button"
            aria-label={t("Reply to {username}", {
              username: comment.author.username,
            })}
            onClick={onReply}
            disabled={posting}
            className="-ms-1 flex min-h-11 min-w-11 cursor-pointer items-center rounded-pill px-1 text-micro font-semibold text-text-2 transition-colors duration-120 ease-standard hover:text-text active:text-text motion-reduce:transition-none"
          >
            {t("Reply")}
          </Pressable>
          {onReport && !posting ? (
            <Pressable
              type="button"
              aria-label={t("Report {username}'s comment", {
                username: comment.author.username,
              })}
              onClick={onReport}
              className="-ms-1 flex min-h-11 min-w-11 cursor-pointer items-center rounded-pill px-1 text-micro font-semibold text-text-2 transition-colors duration-120 ease-standard hover:text-text active:text-text motion-reduce:transition-none"
            >
              {t("Report")}
            </Pressable>
          ) : null}
          {onDelete && !posting ? (
            <Pressable
              type="button"
              aria-label={t("Delete {username}'s comment", {
                username: comment.author.username,
              })}
              onClick={onDelete}
              className="-ms-1 flex min-h-11 min-w-11 cursor-pointer items-center rounded-pill px-1 text-micro font-semibold text-text-2 transition-colors duration-120 ease-standard hover:text-text active:text-text motion-reduce:transition-none"
            >
              {t("Delete")}
            </Pressable>
          ) : null}
        </div>
      </div>
      <Pressable
        type="button"
        aria-label={comment.liked ? t("Unlike comment") : t("Like comment")}
        aria-pressed={comment.liked}
        onClick={onLike}
        disabled={posting}
        className="flex min-h-11 min-w-11 cursor-pointer items-center justify-center gap-1 rounded-pill p-2.5 text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
      >
        <Heart
          size={24}
          filled={comment.liked}
          className={clsx(comment.liked && "text-like")}
        />
        {comment.like_count > 0 ? (
          <span className="tnum font-display text-body font-medium">
            {formatCount(comment.like_count)}
          </span>
        ) : null}
      </Pressable>
    </li>
  );
}

/** Three comment rows as the loaded list draws them: the avatar and two lines. */
function CommentRowsSkeleton() {
  return (
    <div className="flex flex-col gap-3 px-page py-3" aria-hidden="true">
      {[0, 1, 2].map((i) => (
        <div key={i} className="flex items-center gap-3">
          <Bone className="size-11 shrink-0 rounded-pill" />
          <div className="flex flex-1 flex-col gap-2">
            <Bone className="h-3 w-full rounded-pill" />
            <Bone className="h-3 w-1/3 rounded-pill" />
          </div>
        </div>
      ))}
    </div>
  );
}

export function CommentsSkeleton() {
  const t = useT();
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label={t("Loading comments")}
      className="flex flex-col gap-3 px-page py-6"
    >
      {[0, 1, 2].map((i) => (
        <div key={i} className="flex items-center gap-3">
          <Bone className="size-11 shrink-0 rounded-pill" />
          <div className="flex flex-1 flex-col gap-2">
            <Bone className="h-3 w-full rounded-pill" />
            <Bone className="h-3 w-1/3 rounded-pill" />
          </div>
        </div>
      ))}
    </div>
  );
}

export interface CommentListProps {
  status: CommentStatus;
  threads: CommentThread[];
  empty: boolean;
  posting: ReadonlySet<string>;
  designerUsername: string;
  /** The signed-in viewer; Report shows on everyone else's comments. */
  viewerUsername?: string | null;
  hasMore: boolean;
  loadingMore?: boolean;
  loadMoreFailed?: boolean;
  onLike: (commentId: string) => void;
  onReply: (comment: ReelComment) => void;
  /** Deletes a comment the viewer wrote, or any on their own post. */
  onDelete?: (commentId: string) => void;
  onRetry: () => void;
  onLoadMore: () => void;
}

export function CommentList({
  status,
  threads,
  empty,
  posting,
  designerUsername,
  viewerUsername,
  hasMore,
  loadingMore = false,
  loadMoreFailed = false,
  onLike,
  onReply,
  onDelete,
  onRetry,
  onLoadMore,
}: CommentListProps) {
  const t = useT();
  const [reporting, setReporting] = useState<ReelComment | null>(null);
  const reportFor = (c: ReelComment) =>
    viewerUsername && c.author.username !== viewerUsername
      ? () => setReporting(c)
      : undefined;
  const deleteFor = (c: ReelComment) =>
    onDelete &&
    viewerUsername &&
    (c.author.username === viewerUsername ||
      designerUsername === viewerUsername)
      ? () => onDelete(c.id)
      : undefined;
  return (
    <section aria-labelledby="post-comments-title" data-testid="comment-list">
      <h2
        id="post-comments-title"
        className="px-page py-2 text-center font-display text-body-lg font-medium leading-[22px] text-text"
      >
        {t("Comments")}
      </h2>
      {status === "loading" ? <CommentsSkeleton /> : null}
      {status === "error" ? (
        <div
          role="alert"
          className="flex flex-col items-center gap-3 px-8 py-10 text-center"
        >
          <span className="grid size-16 place-items-center rounded-pill bg-raised text-error">
            <CircleAlert size={26} aria-hidden />
          </span>
          <h3 className="font-display text-body-lg font-semibold text-text">
            {t("Couldn’t load comments")}
          </h3>
          <p className="text-caption text-text-2">
            {t("Check your connection and try again.")}
          </p>
          <Button size="sm" onClick={onRetry}>
            {t("Try Again")}
          </Button>
        </div>
      ) : null}
      {empty ? (
        <div className="flex flex-col items-center gap-3 px-8 py-10 text-center">
          <span className="grid size-16 place-items-center rounded-pill bg-accent-tint text-accent-text">
            <MessageCircle size={26} aria-hidden />
          </span>
          <h3 className="font-display text-body-lg font-semibold text-text">
            {t("No comments yet")}
          </h3>
          <p className="text-caption text-text-2">
            {t("Start the conversation.")}
          </p>
        </div>
      ) : null}
      {status === "ready" && threads.length > 0 ? (
        <ul>
          {threads.map(({ comment, replies }) => (
            <li key={comment.id} className="list-none">
              <ul>
                <Row
                  comment={comment}
                  isAuthor={comment.author.username === designerUsername}
                  reply={false}
                  posting={posting.has(comment.id)}
                  onLike={() => onLike(comment.id)}
                  onReply={() => onReply(comment)}
                  onReport={reportFor(comment)}
                  onDelete={deleteFor(comment)}
                />
                {replies.map((r) => (
                  <Row
                    key={r.id}
                    comment={r}
                    isAuthor={r.author.username === designerUsername}
                    reply
                    posting={posting.has(r.id)}
                    onLike={() => onLike(r.id)}
                    onReply={() => onReply(r)}
                    onReport={reportFor(r)}
                    onDelete={deleteFor(r)}
                  />
                ))}
              </ul>
            </li>
          ))}
        </ul>
      ) : null}
      <PagedFooter
        hasMore={hasMore}
        loading={loadingMore}
        failed={loadMoreFailed}
        onLoadMore={onLoadMore}
        count={threads.length}
        skeleton={<CommentRowsSkeleton />}
        testId="comments-footer"
      />
      {reporting ? (
        <ReportDialog
          open
          onOpenChange={(open) => {
            if (!open) setReporting(null);
          }}
          subject={{ kind: "comment", id: reporting.id }}
          blockTarget={{
            username: reporting.author.username,
            name: reporting.author.username,
            avatarUrl: reporting.author.avatar_url,
          }}
        />
      ) : null}
    </section>
  );
}
