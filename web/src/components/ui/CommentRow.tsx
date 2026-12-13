"use client";

// CommentRow — the one comment row: avatar, username with role badges, time
// and an Author tag, the body with @mentions, Reply / Report / Delete and a
// like. `density` is the one real difference: `list` is the post page's
// comments (44 hit avatar, micro header, like with count beside the heart),
// `panel` is the reels sheet (32 avatar, caption header, like with count under
// the heart). A reply indents. `authorHref` makes the avatar and name links.
import { Pressable } from "./Pressable";
import clsx from "clsx";
import Link from "next/link";
import { Heart } from "@/components/icons";
import { formatAgo, formatCount } from "@/lib/format";
import { Avatar } from "./Avatar";
import { RoleBadges, type RoleBadgeFlags } from "./VerifiedBadge";
import { useT } from "@/i18n/I18nProvider";

export interface CommentRowData {
  id: string;
  author: RoleBadgeFlags & { username: string; avatar_url: string | null };
  body: string;
  like_count: number;
  liked: boolean;
  created_at: string;
}

export type CommentRowDensity = "list" | "panel";

export interface CommentRowProps {
  comment: CommentRowData;
  density?: CommentRowDensity;
  /** The commenter is the post's designer: draws the Author tag. */
  isAuthor?: boolean;
  /** Author-profile href: avatar and username become the profile link. */
  authorHref?: string;
  /** Renders dimmed and locked while the optimistic post is in flight. */
  posting?: boolean;
  reply?: boolean;
  onLike?: () => void;
  onReply?: () => void;
  /** Reports the comment; absent on the viewer's own. */
  onReport?: () => void;
  /** Deletes the comment; present for its author and the post's designer. */
  onDelete?: () => void;
  testId?: string;
}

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

const LIST_ACTION =
  "-ms-1 flex min-h-11 min-w-11 cursor-pointer items-center rounded-pill px-1 text-micro font-semibold text-text-2 transition-colors duration-120 ease-standard hover:text-text active:text-text motion-reduce:transition-none";
const PANEL_ACTION =
  "h-6 cursor-pointer text-caption font-semibold text-text-2 transition-colors duration-120 ease-standard hover:text-text";

export function CommentRow({
  comment,
  density = "list",
  isAuthor = false,
  authorHref,
  posting = false,
  reply = false,
  onLike,
  onReply,
  onReport,
  onDelete,
  testId,
}: CommentRowProps) {
  const t = useT();
  const list = density === "list";
  const name = comment.author.username;
  const action = list ? LIST_ACTION : PANEL_ACTION;
  const avatar = (
    <Avatar size={32} ring="gray" name={name} src={comment.author.avatar_url} />
  );
  return (
    <li
      data-testid={testId}
      data-posting={posting || undefined}
      data-liked={comment.liked || undefined}
      className={clsx(
        "flex list-none items-start",
        list
          ? ["gap-2 py-1 pe-2.5", reply ? "ps-14" : "ps-3"]
          : ["gap-3 px-page py-3", reply && "ps-15"],
        posting && "opacity-50",
      )}
    >
      {authorHref ? (
        <Link
          href={authorHref}
          aria-label={t("{username}'s profile", { username: name })}
          data-testid="comment-author-avatar"
          className={clsx(
            "shrink-0",
            list && "grid size-11 place-items-center rounded-pill",
          )}
        >
          {avatar}
        </Link>
      ) : (
        avatar
      )}
      <div className={clsx("min-w-0 flex-1", list && "flex flex-col pt-2.5")}>
        <div
          className={clsx(
            "flex items-center",
            list ? "gap-1.5 text-micro" : "gap-2 text-caption",
          )}
        >
          {authorHref ? (
            <Link
              href={authorHref}
              className="min-w-0 truncate font-display font-bold text-text"
            >
              {name}
            </Link>
          ) : (
            <span className="min-w-0 truncate font-display font-bold text-text">
              {name}
            </span>
          )}
          <RoleBadges person={comment.author} />
          <span className="shrink-0 whitespace-nowrap text-text-2">
            {posting && list ? t("Posting…") : formatAgo(comment.created_at)}
          </span>
          {isAuthor ? (
            <span
              className={clsx(
                "shrink-0 rounded-pill bg-accent-tint px-2 py-0.5 font-semibold",
                list ? "text-text" : "text-micro text-accent-text",
              )}
            >
              {t("Author")}
            </span>
          ) : null}
        </div>
        <Body text={comment.body} />
        <div
          className={clsx("flex items-center", list ? "gap-3" : "mt-2 gap-4")}
        >
          <Pressable
            type="button"
            aria-label={t("Reply to {username}", { username: name })}
            onClick={onReply}
            disabled={list ? posting : undefined}
            className={action}
          >
            {t("Reply")}
          </Pressable>
          {onReport && !posting ? (
            <Pressable
              type="button"
              aria-label={t("Report {username}'s comment", { username: name })}
              onClick={onReport}
              className={action}
            >
              {t("Report")}
            </Pressable>
          ) : null}
          {onDelete && !posting ? (
            <Pressable
              type="button"
              aria-label={t("Delete {username}'s comment", { username: name })}
              onClick={onDelete}
              className={action}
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
        disabled={list ? posting : undefined}
        className={
          list
            ? "flex min-h-11 min-w-11 cursor-pointer items-center justify-center gap-1 rounded-pill p-2.5 text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
            : "flex w-9 shrink-0 flex-col items-center gap-0.5 rounded-card py-1 text-text transition-transform duration-120 ease-standard active:scale-90 motion-reduce:transition-none motion-reduce:active:scale-100"
        }
      >
        <Heart
          size={list ? 24 : 20}
          filled={list ? comment.liked : undefined}
          className={clsx(
            comment.liked && (list ? "text-like" : "fill-like text-like"),
          )}
        />
        {list ? (
          comment.like_count > 0 ? (
            <span className="tnum font-display text-body font-medium">
              {formatCount(comment.like_count)}
            </span>
          ) : null
        ) : (
          <span className="h-4 text-caption tabular-nums">
            {comment.like_count > 0 ? comment.like_count : ""}
          </span>
        )}
      </Pressable>
    </li>
  );
}
