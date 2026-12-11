"use client";

// StatusPill — Figma Status Badge: the 10 order states (icon, tint and Title
// Case label) plus freshness (fresh/aging/stale).
// MI-14: status changes pulse once (scale 1→1.06→1) + color crossfade.
import { useEffect, useRef, useState } from "react";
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

// Figma Status Badge (order states): a tint behind a 12px semibold label
// with a 14px glyph; Title Case labels. Freshness values keep the earlier
// borderless pill (the measurement picker draws them).
const TOKEN_CLASS: Record<StatusPillValue, string> = {
  requested: "text-text-2-text bg-raised",
  cancelled: "text-text-2-text bg-raised",
  quoted: "text-text bg-accent-tint",
  in_progress: "text-text bg-accent-tint",
  shipped: "text-text bg-accent-tint",
  paid: "text-success-text bg-fits-tint",
  delivered: "text-success-text bg-fits-tint",
  disputed: "text-warn-text bg-tight-tint",
  refunded: "text-text-2-text border border-border",
  declined: "text-error bg-error/14",
  fresh: "text-success-text bg-fits-tint",
  aging: "text-warn-text bg-tight-tint",
  stale: "text-text-2-text border border-border",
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
    <span
      data-status={status}
      className={clsx(
        "inline-flex h-6 items-center gap-1.5 whitespace-nowrap rounded-pill px-3 text-micro font-semibold",
        "transition-colors duration-200 ease-standard motion-reduce:transition-none",
        TOKEN_CLASS[status],
        pulse &&
          "animate-[status-pulse_300ms_var(--ap-ease-standard)] motion-reduce:animate-none",
        className,
      )}
    >
      {Icon ? <Icon size={14} aria-hidden /> : null}
      {label(status)}
    </span>
  );
}
