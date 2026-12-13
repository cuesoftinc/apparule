"use client";

// NoticeRow — Figma Banner Row: a glyph, a one-line title and a muted line
// above a hairline, with an optional trailing action. Order status, the
// stale-snapshot warning, failed submits, review and pause notices and the
// event banners all use it; `bare` drops the list inset for a row that sits
// inside a padded container.
import type { ReactNode } from "react";
import clsx from "clsx";
import {
  CircleAlert,
  Bell,
  Check,
  type IconComponent,
} from "@/components/icons";

export type NoticeIcon = "bell" | "check" | "alert";
export type NoticeTone = "accent" | "success" | "warn" | "error";

const ICON = { bell: Bell, check: Check, alert: CircleAlert } as const;

export interface NoticeRowProps {
  /** A named glyph, or any icon of the set. */
  icon: NoticeIcon | IconComponent;
  title: string;
  line?: ReactNode;
  /** Trailing slot (Try Again, a link). */
  action?: ReactNode;
  /** The row only, with no list inset around it. */
  bare?: boolean;
  /** Glyph colour; defaults by icon (bell accent, check success, alert warn). */
  tone?: NoticeTone;
  /** Alerts announce themselves; status rows stay quiet. */
  role?: "status" | "alert";
  className?: string;
  testId?: string;
  /** From 744 the glyph and the hairline start at the row's own edges. */
  flush?: boolean;
}

const DEFAULT_TONE: Record<NoticeIcon, NoticeTone> = {
  bell: "accent",
  check: "success",
  alert: "warn",
};

export function NoticeRow({
  icon,
  title,
  line,
  action,
  bare = false,
  tone,
  role = "status",
  className,
  testId,
  flush = false,
}: NoticeRowProps) {
  const Icon = typeof icon === "string" ? ICON[icon] : icon;
  const colour =
    tone ?? (typeof icon === "string" ? DEFAULT_TONE[icon] : "accent");
  const row = (
    <div
      role={role}
      data-testid={testId}
      className={clsx(
        "flex items-center gap-3 border-b border-border px-page py-2.5",
        flush && "md:px-0",
        bare && className,
      )}
    >
      <Icon
        size={24}
        aria-hidden
        className={clsx(
          "shrink-0",
          colour === "accent" && "text-accent",
          colour === "success" && "text-success",
          colour === "warn" && "text-warn",
          colour === "error" && "text-error",
        )}
      />
      <div className="flex min-w-0 flex-1 flex-col gap-0.5">
        <p className="text-body font-semibold text-text">{title}</p>
        {line ? <p className="text-micro text-text-2">{line}</p> : null}
      </div>
      {action}
    </div>
  );
  if (bare) return row;
  return (
    <div className={clsx("px-page py-1", flush && "md:px-0", className)}>
      {row}
    </div>
  );
}
