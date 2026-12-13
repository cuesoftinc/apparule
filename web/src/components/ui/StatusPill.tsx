"use client";

// StatusPill — Figma Status Badge: the 10 order states (icon, tint and Title
// Case label) plus freshness (fresh/aging/stale).
// MI-14: status changes pulse once (scale 1→1.06→1) + color crossfade.
import {
  useEffect,
  useRef,
  useState,
  type HTMLAttributes,
  type ReactNode,
} from "react";
import clsx from "clsx";
import {
  Calendar,
  Clock,
  Eye,
  Play,
  X,
  type IconComponent,
} from "@/components/icons";
import type { OrderStatus } from "@/models";
import type { Freshness } from "@/models";
import { tNow } from "@/i18n/marker";

export type StatusPillValue = OrderStatus | Freshness;

export type PillTone =
  "neutral" | "accent" | "success" | "warn" | "error" | "outline" | "media";

// Figma Status Badge: a tint behind a 12px semibold label with a 14px glyph;
// Title Case labels. Every pill in the app is this one, the domains map their
// state to a tone.
const PILL_TONE: Record<PillTone, string> = {
  neutral: "text-text-2-text bg-raised",
  accent: "text-text bg-accent-tint",
  success: "text-success-text bg-fits-tint",
  warn: "text-warn-text bg-tight-tint",
  error: "text-error bg-error/14",
  outline: "text-text-2-text border border-border",
  media: "bg-media-pill text-on-media",
};

export interface PillProps extends HTMLAttributes<HTMLSpanElement> {
  tone: PillTone;
  /** A 14px glyph before the label. */
  icon?: IconComponent;
  children: ReactNode;
}

/** The one pill: h-6, 12px semibold label, optional glyph, tone-coloured. */
export function PillBadge({
  tone,
  icon: Icon,
  children,
  className,
  ...rest
}: PillProps) {
  return (
    <span
      {...rest}
      className={clsx(
        "inline-flex h-6 shrink-0 items-center gap-1.5 whitespace-nowrap rounded-pill px-3 text-micro font-semibold",
        PILL_TONE[tone],
        className,
      )}
    >
      {Icon ? <Icon size={14} aria-hidden /> : null}
      {children}
    </span>
  );
}

const STATUS_TONE: Record<StatusPillValue, PillTone> = {
  requested: "neutral",
  cancelled: "neutral",
  quoted: "accent",
  in_progress: "accent",
  shipped: "accent",
  paid: "success",
  delivered: "success",
  disputed: "warn",
  refunded: "outline",
  declined: "error",
  fresh: "success",
  aging: "warn",
  stale: "outline",
};

const ICON: Partial<Record<StatusPillValue, IconComponent>> = {
  quoted: Calendar,
  in_progress: Calendar,
  shipped: Calendar,
  paid: Play,
  delivered: Play,
  disputed: Eye,
  declined: X,
  fresh: Play,
  aging: Clock,
};

const ORDER_STATUS_KEYS = new Set<StatusPillValue>([
  "requested",
  "quoted",
  "paid",
  "in_progress",
  "shipped",
  "delivered",
  "refunded",
  "declined",
  "disputed",
  "cancelled",
]);

export interface StatusPillProps {
  status: StatusPillValue;
  className?: string;
}

/** Order states read in Title Case; a fresh snapshot reads Active. */
function label(status: StatusPillValue): string {
  if (status === "fresh") return tNow("Active");
  const words = status.split("_");
  if (!ORDER_STATUS_KEYS.has(status)) {
    const text = words.join(" ");
    return text.charAt(0).toUpperCase() + text.slice(1);
  }
  return words.map((w) => w.charAt(0).toUpperCase() + w.slice(1)).join(" ");
}

export function StatusPill({ status, className }: StatusPillProps) {
  const [pulse, setPulse] = useState(false);
  const previous = useRef(status);
  const Icon = ICON[status];

  // MI-14: pulse once when the status value changes.
  useEffect(() => {
    if (previous.current !== status) {
      previous.current = status;
      setPulse(true);
      const t = setTimeout(() => setPulse(false), 300);
      return () => clearTimeout(t);
    }
  }, [status]);

  return (
    <PillBadge
      data-status={status}
      tone={STATUS_TONE[status]}
      icon={Icon}
      className={clsx(
        "transition-colors duration-200 ease-standard motion-reduce:transition-none",
        pulse &&
          "animate-[status-pulse_300ms_var(--ap-ease-standard)] motion-reduce:animate-none",
        className,
      )}
    >
      {label(status)}
    </PillBadge>
  );
}
