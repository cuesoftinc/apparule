"use client";

// NoticeRow — Figma Banner Row: a glyph, a one-line title and a muted line
// above a hairline. Order status (bell, check, alert), the stale-snapshot
// warning and failed submits all use it.
import clsx from "clsx";
import { AlertCircle, Bell, Check } from "lucide-react";

export type NoticeIcon = "bell" | "check" | "alert";
export type NoticeTone = "accent" | "success" | "warn" | "error";

const ICON = { bell: Bell, check: Check, alert: AlertCircle } as const;

export interface NoticeRowProps {
  icon: NoticeIcon;
  title: string;
  line?: string;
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
  tone,
  role = "status",
  className,
  testId,
  flush = false,
}: NoticeRowProps) {
  const Icon = ICON[icon];
  const colour = tone ?? DEFAULT_TONE[icon];
  return (
    <div className={clsx("px-4 py-1", flush && "md:px-0", className)}>
      <div
        role={role}
        data-testid={testId}
        className={clsx(
          "flex items-center gap-3 border-b border-border px-4 py-2.5",
          flush && "md:px-0",
        )}
      >
        <Icon
          size={24}
          strokeWidth={1.5}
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
      </div>
    </div>
  );
}
