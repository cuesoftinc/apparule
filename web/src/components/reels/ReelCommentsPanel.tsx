"use client";

// ReelCommentsPanel — Figma `Comments Sheet State` 1080:21869: title, the
// thread (replies indented, Author tag, comment likes), Quick Reactions and the
// Composer, with loading, empty and error states. A side panel on wide
// windows, the body of a bottom sheet on a phone. Always on the dark scheme
// like the stage it sits beside.
import { Pressable } from "@/components/ui/Pressable";
import {
  useEffect,
  useId,
  useRef,
  useState,
  type FormEvent,
  type KeyboardEvent,
} from "react";
import clsx from "clsx";
import { CircleAlert, Heart, MessageCircle, Send, X } from "lucide-react";
import { Avatar } from "@/components/ui/Avatar";
import { ReportDialog } from "@/components/dashboard/safety/ReportDialog";
import { Button } from "@/components/ui/Button";
import { formatAgo } from "@/lib/format";
import {
  COMMENT_MAX,
  useReelComments,
  type CommentAuthorSeed,
} from "@/controllers/use-reel-comments";
import type { ReelComment } from "@/models/entities/reel";
import { useT } from "@/i18n/I18nProvider";

export const QUICK_REACTIONS = ["❤️", "😂", "😮", "😍", "👏", "🔥", "😢", "🙌"];

export interface ReelCommentsPanelProps {
  reelId: string;
  /** The Reel's designer: their comments carry the Author tag. */
  designerId: string;
  me: CommentAuthorSeed | null;
  onClose: () => void;
  onCountChange?: (reelId: string, delta: number) => void;
  variant?: "panel" | "sheet";
  className?: string;
}

function Body({ text, author }: { text: string; author: boolean }) {
  const parts = text.split(/(@[\w.]+)/g);
  return (
    <p
      className={clsx(
        "whitespace-pre-wrap break-words text-body",
        author ? "text-accent-text" : "text-text",
      )}
    >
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
}

function Row({
  comment,
  isAuthor,
  reply,
  posting,
  onLike,
  onReply,
  onReport,
}: RowProps) {
  const t = useT();
  return (
    <li
      data-testid="reel-comment"
      data-posting={posting || undefined}
      className={clsx(
        "flex items-start gap-3 px-4 py-3",
        reply && "ps-[60px]",
        posting && "opacity-50",
      )}
    >
      <Avatar
        size={32}
        ring="gray"
        name={comment.author.username}
        src={comment.author.avatar_url}
      />
      <div className="min-w-0 flex-1">
        <div className="flex items-center gap-2 text-caption">
          <span className="truncate font-display font-bold text-text">
            {comment.author.username}
          </span>
          <span className="text-text-2">{formatAgo(comment.created_at)}</span>
          {isAuthor ? (
            <span className="rounded-pill bg-accent-tint px-2 py-0.5 text-micro font-semibold text-accent-text">
              {t("Author")}
            </span>
          ) : null}
        </div>
        <Body text={comment.body} author={isAuthor} />
        <div className="mt-2 flex items-center gap-4">
          <Pressable
            type="button"
            aria-label={t("Reply to {username}", {
              username: comment.author.username,
            })}
            onClick={onReply}
            className="h-6 cursor-pointer text-caption font-semibold text-text-2 transition-colors duration-120 ease-standard hover:text-text"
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
              className="h-6 cursor-pointer text-caption font-semibold text-text-2 transition-colors duration-120 ease-standard hover:text-text"
            >
              {t("Report")}
            </Pressable>
          ) : null}
        </div>
      </div>
      <Pressable
        type="button"
        aria-label={comment.liked ? t("Unlike comment") : t("Like comment")}
        aria-pressed={comment.liked}
        onClick={onLike}
        className="flex w-9 shrink-0 flex-col items-center gap-0.5 rounded-card py-1 text-text transition-transform duration-120 ease-standard active:scale-90 motion-reduce:transition-none motion-reduce:active:scale-100"
      >
        <Heart
          size={20}
          className={clsx(comment.liked && "fill-like text-like")}
        />
        <span className="text-caption tabular-nums">{comment.like_count}</span>
      </Pressable>
    </li>
  );
}

function Skeleton() {
  const t = useT();
  const bone =
    "animate-pulse rounded-pill bg-border motion-reduce:animate-none";
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label={t("Loading comments")}
      className="flex min-h-full flex-col justify-center gap-5 px-4"
    >
      {[0, 1, 2].map((i) => (
        <div key={i} className="flex items-start gap-3">
          <span className={`size-10 shrink-0 ${bone}`} />
          <div className="flex flex-1 flex-col gap-2 pt-1">
            <span className={`h-3 w-full ${bone}`} />
            <span className={`h-3 w-1/3 ${bone}`} />
          </div>
        </div>
      ))}
    </div>
  );
}

export function ReelCommentsPanel({
  reelId,
  designerId,
  me,
  onClose,
  onCountChange,
  variant = "panel",
  className,
}: ReelCommentsPanelProps) {
  const t = useT();
  const titleId = useId();
  const comments = useReelComments(reelId, me, onCountChange);
  const [draft, setDraft] = useState("");
  const [replyTo, setReplyTo] = useState<ReelComment | null>(null);
  const inputRef = useRef<HTMLInputElement>(null);
  const endRef = useRef<HTMLDivElement>(null);
  const threadCount = comments.threads.length;

  useEffect(() => {
    endRef.current?.scrollIntoView?.({ block: "nearest" });
  }, [threadCount, comments.posting.size]);

  const submit = async (e?: FormEvent) => {
    e?.preventDefault();
    const text = draft.trim();
    if (!text || text.length > COMMENT_MAX) return;
    const parent = replyTo?.id ?? null;
    setDraft("");
    setReplyTo(null);
    const ok = await comments.send(text, parent);
    if (!ok) setDraft(text);
  };

  const onKeyDown = (e: KeyboardEvent<HTMLElement>) => {
    if (e.key === "Escape") {
      e.stopPropagation();
      onClose();
    }
  };

  const startReply = (c: ReelComment) => {
    setReplyTo(c);
    inputRef.current?.focus();
  };

  const [reporting, setReporting] = useState<ReelComment | null>(null);
  const reportFor = (c: ReelComment) =>
    me && c.author.username !== me.username ? () => setReporting(c) : undefined;

  const react = (emoji: string) => {
    setDraft((d) => (d + emoji).slice(0, COMMENT_MAX));
    inputRef.current?.focus();
  };

  return (
    <section
      data-theme="dark"
      aria-labelledby={titleId}
      onKeyDown={onKeyDown}
      className={clsx(
        "flex min-h-0 flex-col overflow-hidden bg-bg text-text",
        variant === "panel" ? "rounded-[16px]" : "rounded-t-[24px]",
        className,
      )}
    >
      {/* The panel beside the player has its own title row and Close, as
          the sheet does: the reel's comment button is not the only way out. */}
      <header
        className={clsx(
          "relative flex shrink-0 items-center justify-center",
          variant === "panel"
            ? "h-14 border-b border-border px-14"
            : "h-[38px]",
        )}
      >
        <h2
          id={titleId}
          className="font-display text-[18px] font-semibold leading-[22px]"
        >
          {t("Comments")}
        </h2>
        <Pressable
          type="button"
          aria-label={t("Close comments")}
          onClick={onClose}
          className={clsx(
            "absolute grid size-11 cursor-pointer place-items-center rounded-pill text-text-2 transition-colors duration-120 ease-standard hover:bg-hover hover:text-text active:bg-pressed motion-reduce:transition-none",
            variant === "panel" ? "end-1.5" : "end-2",
          )}
        >
          <X size={20} />
        </Pressable>
      </header>

      <div
        className="relative min-h-0 flex-1 overflow-y-auto"
        data-testid="reel-comment-list"
      >
        {comments.status === "loading" ? <Skeleton /> : null}
        {comments.status === "error" ? (
          <div
            role="alert"
            className="flex min-h-full flex-col items-center justify-center gap-3 px-8 text-center"
          >
            <span className="grid size-16 place-items-center rounded-pill bg-raised text-error">
              <CircleAlert size={26} />
            </span>
            <h3 className="font-display text-body-lg font-semibold">
              {t("Couldn’t load comments")}
            </h3>
            <p className="text-caption text-text-2">
              {t("Check your connection and try again.")}
            </p>
            <Button onClick={comments.retry}>{t("Try Again")}</Button>
          </div>
        ) : null}
        {comments.empty ? (
          <div className="flex min-h-full flex-col items-center justify-center gap-3 px-8 text-center">
            <span className="grid size-16 place-items-center rounded-pill bg-accent-tint text-accent-text">
              <MessageCircle size={26} />
            </span>
            <h3 className="font-display text-body-lg font-semibold">
              {t("No comments yet")}
            </h3>
            <p className="text-caption text-text-2">
              {t("Start the conversation.")}
            </p>
          </div>
        ) : null}
        {comments.status === "ready" && threadCount > 0 ? (
          <ul>
            {comments.threads.map(({ comment, replies }) => (
              <li key={comment.id} className="list-none">
                <ul>
                  <Row
                    comment={comment}
                    isAuthor={comment.author.id === designerId}
                    reply={false}
                    posting={comments.posting.has(comment.id)}
                    onLike={() => comments.toggleLike(comment.id)}
                    onReply={() => startReply(comment)}
                    onReport={reportFor(comment)}
                  />
                  {replies.map((r) => (
                    <Row
                      key={r.id}
                      comment={r}
                      isAuthor={r.author.id === designerId}
                      reply
                      posting={comments.posting.has(r.id)}
                      onLike={() => comments.toggleLike(r.id)}
                      onReply={() => startReply(r)}
                      onReport={reportFor(r)}
                    />
                  ))}
                </ul>
              </li>
            ))}
          </ul>
        ) : null}
        {comments.hasMore ? (
          <div className="flex justify-center py-3">
            <Button kind="secondary" size="sm" onClick={comments.loadMore}>
              {t("Show More Comments")}
            </Button>
          </div>
        ) : null}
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
        <div ref={endRef} />
      </div>

      {comments.status === "ready" && threadCount > 0 ? (
        <div
          role="group"
          aria-label={t("Quick reactions")}
          className="flex shrink-0 items-center justify-between px-4 py-1"
        >
          {QUICK_REACTIONS.map((emoji) => (
            <Pressable
              key={emoji}
              type="button"
              aria-label={t("React {emoji}", { emoji: emoji })}
              onClick={() => react(emoji)}
              className="grid size-11 place-items-center rounded-pill text-[22px] transition-[transform,background-color] duration-120 ease-standard hover:bg-hover active:scale-90 active:bg-pressed motion-reduce:transition-none motion-reduce:active:scale-100"
            >
              {emoji}
            </Pressable>
          ))}
        </div>
      ) : null}

      {replyTo ? (
        <div className="flex shrink-0 items-center justify-between px-4 pb-1 text-caption text-text-2">
          <span>
            {t("Replying to @")}
            {replyTo.author.username}
          </span>
          <Pressable
            type="button"
            aria-label={t("Cancel reply")}
            onClick={() => setReplyTo(null)}
            className="grid size-8 place-items-center rounded-pill hover:bg-hover active:bg-pressed"
          >
            <X size={16} />
          </Pressable>
        </div>
      ) : null}
      {comments.sendFailed ? (
        <p role="alert" className="shrink-0 px-4 pb-1 text-caption text-error">
          {t("Couldn’t post your comment. Try again.")}
        </p>
      ) : null}
      <form
        onSubmit={submit}
        className="flex h-16 shrink-0 items-center gap-2 px-4"
      >
        <Avatar size={32} name={me?.username ?? "You"} src={me?.avatar_url} />
        <input
          ref={inputRef}
          type="text"
          value={draft}
          maxLength={COMMENT_MAX}
          onChange={(e) => setDraft(e.target.value)}
          placeholder={t("Add a comment…")}
          aria-label={t("Add a comment")}
          className="h-11 min-w-0 flex-1 rounded-pill border border-line-strong bg-transparent px-4 text-body text-text placeholder:text-text-2"
        />
        <Pressable
          type="submit"
          aria-label={t("Post comment")}
          disabled={!draft.trim()}
          className="grid size-11 place-items-center rounded-pill text-accent-text transition-[transform,background-color] duration-120 ease-standard enabled:hover:bg-hover enabled:active:scale-90 enabled:active:bg-pressed disabled:text-text-2 disabled:opacity-60 motion-reduce:transition-none motion-reduce:enabled:active:scale-100"
        >
          <Send size={20} />
        </Pressable>
      </form>
    </section>
  );
}
