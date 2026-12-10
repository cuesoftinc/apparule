"use client";

// Small shared parts of the Messages screens: a round photo with initials
// fallback at any size, the 8 px unread dot, the round icon control, and the
// time labels of rows and day dividers.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import Image from "next/image";
import type { ButtonHTMLAttributes, ReactNode } from "react";
import { pickLocale } from "@/i18n/active";
import { tNow } from "@/i18n/marker";

/** The Figma Avatar: hairline border, photo cropped to a circle. */
export function Face({
  src,
  name,
  size,
  className,
  ringed = false,
}: {
  src?: string | null;
  name: string;
  size: number;
  className?: string;
  /** A 2 px surface keyline, for a photo that overlaps another. */
  ringed?: boolean;
}) {
  const box = { width: size, height: size };
  const initials = name
    .split(/[\s._-]+/)
    .filter(Boolean)
    .slice(0, 2)
    .map((p) => p[0]?.toUpperCase())
    .join("");
  return (
    <span
      data-testid="face"
      style={box}
      className={clsx(
        "relative inline-block shrink-0 overflow-hidden rounded-pill border",
        ringed ? "border-2 border-bg" : "border-border",
        className,
      )}
    >
      {src ? (
        <Image
          src={src}
          alt=""
          {...box}
          style={box}
          className="size-full rounded-pill object-cover"
        />
      ) : (
        <span
          aria-hidden="true"
          style={box}
          className="grid select-none place-items-center bg-border text-micro font-semibold text-text-2"
        >
          {initials}
        </span>
      )}
    </span>
  );
}

export function UnreadDot({ className }: { className?: string }) {
  return (
    <span
      aria-hidden="true"
      data-testid="unread-dot"
      className={clsx("size-2 shrink-0 rounded-pill bg-accent", className)}
    />
  );
}

/** A 44 px round icon control: pointer, hover, pressed and focus states. */
export function RoundButton({
  label,
  children,
  className,
  ...rest
}: {
  label: string;
  children: ReactNode;
} & Omit<ButtonHTMLAttributes<HTMLButtonElement>, "aria-label">) {
  return (
    <Pressable
      type="button"
      aria-label={label}
      className={clsx(
        "grid size-11 shrink-0 place-items-center rounded-pill text-text",
        "transition-colors duration-120 ease-standard motion-reduce:transition-none",
        "enabled:hover:bg-hover enabled:active:bg-pressed disabled:opacity-40",
        className,
      )}
      {...rest}
    >
      {children}
    </Pressable>
  );
}

const MINUTE = 60_000;

/** "2m", "14m", "1h", "3h", "1d", "2w", then a date (Conversation Row). */
export function formatInboxAge(iso: string, now: Date = new Date()): string {
  const ms = Math.max(0, now.getTime() - new Date(iso).getTime());
  const minutes = Math.floor(ms / MINUTE);
  if (minutes < 1) return "now";
  if (minutes < 60) return `${minutes}m`;
  const hours = Math.floor(minutes / 60);
  if (hours < 24) return `${hours}h`;
  const days = Math.floor(hours / 24);
  if (days < 7) return `${days}d`;
  if (days < 30) return `${Math.floor(days / 7)}w`;
  return new Date(iso).toLocaleDateString(pickLocale("en-GB"), {
    day: "numeric",
    month: "short",
  });
}

const dayKey = (d: Date) => `${d.getFullYear()}-${d.getMonth()}-${d.getDate()}`;

/** The day a message belongs to, as the date divider reads it. */
export function dayLabel(iso: string, now: Date = new Date()): string {
  const at = new Date(iso);
  if (dayKey(at) === dayKey(now)) return tNow("Today");
  const yesterday = new Date(now.getTime() - 24 * 60 * MINUTE);
  if (dayKey(at) === dayKey(yesterday)) return tNow("Yesterday");
  return at.toLocaleDateString(pickLocale("en-GB"), {
    day: "numeric",
    month: "short",
  });
}

export { dayKey };
