"use client";

// ReelSideActions — Figma `Reel Side Actions` 1080:20931: Like, Comment,
// Repost (RP1), Share and Save, 44 px circles with a count below. The sponsored
// card carries no Repost control (SI-6, RP1). More reports the Reel (D81).
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import {
  Bookmark,
  Ellipsis,
  Heart,
  MessageCircle,
  Repeat2,
  Send,
} from "lucide-react";
import { formatCount } from "@/lib/format";
import type { Reel } from "@/models/entities/reel";
import { HangerIcon } from "@/components/icons/HangerIcon";
import { useT } from "@/i18n/I18nProvider";

export interface ReelSideActionsProps {
  reel: Reel;
  onLike: () => void;
  onComment: () => void;
  onRepost: () => void;
  onShare: () => void;
  onSave: () => void;
  /** Reports the Reel; absent on the viewer's own and on a sponsored one. */
  onMore?: () => void;
  commentsOpen?: boolean;
  /** `phone` sits over the poster: glass circles and light counts. */
  tone?: "ground" | "media";
  className?: string;
}

interface ActionProps {
  label: string;
  count?: number;
  pressed?: boolean;
  onClick: () => void;
  tone: "ground" | "media";
  children: React.ReactNode;
}

function Action({
  label,
  count,
  pressed,
  onClick,
  tone,
  children,
}: ActionProps) {
  return (
    <div className="flex w-11 flex-col items-center gap-1">
      <Pressable
        type="button"
        aria-label={label}
        aria-pressed={pressed}
        onClick={onClick}
        className={clsx(
          "grid size-11 place-items-center rounded-pill",
          "transition-[transform,background-color] duration-120 ease-standard active:scale-90 motion-reduce:transition-none motion-reduce:active:scale-100",
          tone === "ground"
            ? "bg-raised text-text hover:bg-hover active:bg-pressed"
            : "text-on-media hover:bg-white/15 active:bg-white/25",
        )}
      >
        {children}
      </Pressable>
      {count !== undefined ? (
        <span
          className={clsx(
            "h-4 text-micro tabular-nums",
            tone === "ground" ? "text-text-2" : "text-on-media",
          )}
        >
          {count > 0 ? formatCount(count) : ""}
        </span>
      ) : null}
    </div>
  );
}

export function ReelSideActions({
  reel,
  onLike,
  onComment,
  onRepost,
  onShare,
  onSave,
  onMore,
  commentsOpen,
  tone = "ground",
  className,
}: ReelSideActionsProps) {
  const t = useT();
  const sponsored = Boolean(reel.sponsored);
  return (
    <div
      role="group"
      aria-label={t("Reel actions")}
      className={clsx("flex flex-col items-center gap-4", className)}
    >
      <Action
        tone={tone}
        label={reel.liked ? t("Unlike") : t("Like")}
        pressed={reel.liked}
        count={reel.like_count}
        onClick={onLike}
      >
        <Heart
          size={22}
          className={clsx(reel.liked && "fill-like text-like")}
        />
      </Action>
      <Action
        tone={tone}
        label={t("Comment")}
        pressed={commentsOpen}
        count={reel.comment_count}
        onClick={onComment}
      >
        <MessageCircle size={22} />
      </Action>
      {sponsored ? null : (
        <Action
          tone={tone}
          label={reel.reposted ? t("Remove repost") : t("Repost")}
          pressed={reel.reposted}
          count={reel.repost_count}
          onClick={onRepost}
        >
          <Repeat2
            size={22}
            className={clsx(reel.reposted && "text-accent-text")}
            strokeWidth={reel.reposted ? 2.5 : 2}
          />
        </Action>
      )}
      <Action
        tone={tone}
        label={t("Share")}
        count={reel.share_count ?? 0}
        onClick={onShare}
      >
        <Send size={22} />
      </Action>
      <Action
        tone={tone}
        label={reel.saved ? t("Remove from saved") : t("Save")}
        pressed={reel.saved}
        count={reel.save_count ?? 0}
        onClick={onSave}
      >
        {tone === "media" ? (
          <HangerIcon size={22} filled={reel.saved} />
        ) : (
          <Bookmark size={22} className={clsx(reel.saved && "fill-current")} />
        )}
      </Action>
      {onMore ? (
        <Action tone={tone} label={t("More")} onClick={onMore}>
          <Ellipsis size={22} />
        </Action>
      ) : null}
    </div>
  );
}
