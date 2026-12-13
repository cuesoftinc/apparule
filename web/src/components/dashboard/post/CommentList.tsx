"use client";

// CommentList — Figma "Comments Sheet State" list: a centred Comments title,
// threaded rows (Author tag, @mention colour, Reply, like with count; a reply
// indents 56 px), and the loading, empty and error states. Renders inside the
// scroll area its parent owns.
import { useState } from "react";
import { CircleAlert, MessageCircle } from "@/components/icons";
import { Button } from "@/components/ui/Button";
import { PagedFooter } from "@/components/ui/PagedFooter";
import type {
  CommentStatus,
  CommentThread,
} from "@/controllers/use-reel-comments";
import type { ReelComment } from "@/models/entities/reel";
import { ReportDialog } from "../safety/ReportDialog";
import { useT } from "@/i18n/I18nProvider";
import { Bone } from "@/components/ui/Skeleton";
import { CommentRow } from "@/components/ui/CommentRow";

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
                <CommentRow
                  comment={comment}
                  testId="post-comment"
                  authorHref={`/dashboard/${comment.author.username}`}
                  isAuthor={comment.author.username === designerUsername}
                  posting={posting.has(comment.id)}
                  onLike={() => onLike(comment.id)}
                  onReply={() => onReply(comment)}
                  onReport={reportFor(comment)}
                  onDelete={deleteFor(comment)}
                />
                {replies.map((r) => (
                  <CommentRow
                    key={r.id}
                    comment={r}
                    testId="post-comment"
                    authorHref={`/dashboard/${r.author.username}`}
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
