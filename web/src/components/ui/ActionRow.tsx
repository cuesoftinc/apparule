"use client";

// ActionRow — Figma Feed Post "Actions": Like · Comment · Repost · Share
// (each with its compact count) then a spacer and Save (the hanger glyph). Every control is a
// 44px target with hover, pressed and focus states; a sponsored post carries
// no Repost control (api.md, D77).
import { Pressable } from "./Pressable";
import { useEffect, useRef, useState, type ReactNode } from "react";
import clsx from "clsx";
import {
  Heart,
  MessageCircle,
  Repeat2,
  Send,
} from "@/components/icons/first-load";
import { HangerIcon } from "@/components/icons/HangerIcon";
import { formatCount } from "@/lib/format";
import { useT } from "@/i18n/I18nProvider";

export interface ActionRowProps {
  liked: boolean;
  saved: boolean;
  reposted?: boolean;
  likeCount: number;
  commentCount?: number;
  repostCount?: number;
  shareCount?: number;
  /** Sponsored cards carry no repost control. */
  hideRepost?: boolean;
  onToggleLike: () => void;
  onToggleSave: () => void;
  onToggleRepost?: () => void;
  onComment?: () => void;
  onShare?: () => void;
  className?: string;
}

/** Display-only Action (a sample post on the landing): the same 44px anatomy, nothing to press. */
export function DisplayAction({
  children,
  className,
}: {
  children: ReactNode;
  className?: string;
}) {
  return (
    <span
      className={clsx(
        "inline-flex min-h-11 min-w-11 items-center justify-center gap-1 rounded-pill p-2.5 text-text",
        className,
      )}
    >
      {children}
    </span>
  );
}

function Action({
  label,
  count,
  pressed,
  onClick,
  children,
}: {
  label: string;
  count?: number;
  pressed?: boolean;
  onClick?: () => void;
  children: ReactNode;
}) {
  return (
    <Pressable
      type="button"
      aria-label={
        count !== undefined ? `${label}, ${formatCount(count)}` : label
      }
      aria-pressed={pressed}
      onClick={onClick}
      className={clsx(
        "flex min-h-11 min-w-10 cursor-pointer items-center justify-center gap-1.5 rounded-pill px-2 py-2.5 text-text",
        "transition-colors duration-120 ease-standard motion-reduce:transition-none",
        "hover:bg-hover active:bg-pressed",
      )}
    >
      {children}
      {count !== undefined ? (
        <span className="tnum font-display text-body font-medium text-text">
          {formatCount(count)}
        </span>
      ) : null}
    </Pressable>
  );
}

export function ActionRow({
  liked,
  saved,
  reposted = false,
  likeCount,
  commentCount,
  repostCount,
  shareCount,
  hideRepost = false,
  onToggleLike,
  onToggleSave,
  onToggleRepost,
  onComment,
  onShare,
  className,
}: ActionRowProps) {
  const t = useT();
  const [likeBurst, setLikeBurst] = useState(false);
  const [saveDip, setSaveDip] = useState(false);
  const dipTimer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  const burstTimer = useRef<ReturnType<typeof setTimeout> | undefined>(
    undefined,
  );
  useEffect(
    () => () => {
      clearTimeout(dipTimer.current);
      clearTimeout(burstTimer.current);
    },
    [],
  );

  return (
    <div
      data-liked={liked}
      data-saved={saved}
      className={clsx("flex items-center", className)}
    >
      <Action
        label={liked ? t("Unlike") : t("Like")}
        pressed={liked}
        count={likeCount}
        onClick={() => {
          if (!liked) {
            setLikeBurst(true);
            clearTimeout(burstTimer.current);
            burstTimer.current = setTimeout(() => setLikeBurst(false), 240);
          }
          onToggleLike();
        }}
      >
        <Heart
          size={24}
          filled={liked}
          className={clsx(
            liked ? "text-like" : "text-text",
            likeBurst &&
              "animate-[like-burst_240ms_var(--ap-ease-standard)] motion-reduce:animate-none",
          )}
        />
      </Action>
      <Action label={t("Comments")} count={commentCount} onClick={onComment}>
        <MessageCircle size={24} />
      </Action>
      {hideRepost ? null : (
        <Action
          label={reposted ? t("Undo repost") : t("Repost")}
          pressed={reposted}
          count={repostCount}
          onClick={onToggleRepost}
        >
          <Repeat2 size={24} className={clsx(reposted && "text-accent")} />
        </Action>
      )}
      <Action label={t("Share")} count={shareCount} onClick={onShare}>
        <Send size={24} />
      </Action>
      <span aria-live="polite" className="sr-only">
        {liked
          ? t("Liked. {likeCount} likes", { likeCount: likeCount })
          : t("{likeCount} likes", { likeCount: likeCount })}
      </span>
      <span className="flex-1" />
      <Action
        label={saved ? t("Remove from saved") : t("Save")}
        pressed={saved}
        onClick={() => {
          setSaveDip(true);
          clearTimeout(dipTimer.current);
          dipTimer.current = setTimeout(() => setSaveDip(false), 200);
          onToggleSave();
        }}
      >
        <HangerIcon
          size={24}
          filled={saved}
          className={clsx(
            "text-text",
            saveDip &&
              "animate-[save-dip_200ms_var(--ap-ease-standard)] motion-reduce:animate-none",
          )}
        />
      </Action>
    </div>
  );
}
