"use client";

// Status Badge (Figma): a pill with the campaign's status and its glyph.
import clsx from "clsx";
import {
  CalendarDays,
  Check,
  ChartNoAxesColumn,
  CircleAlert,
  Eye,
  Play,
  type IconComponent,
} from "@/components/icons";
import type { AdStatus } from "@/models/entities/ads";
import { STATUS_META, type AdStatusTone } from "./ads-format";

const TONE: Record<AdStatusTone, string> = {
  success: "bg-fits-tint text-success-text",
  accent: "bg-accent-tint text-accent-text",
  warn: "bg-tight-tint text-warn-text",
  error: "border border-error/30 bg-bg text-error",
  neutral: "border border-border bg-bg text-text-2",
};

// Budget Used and Ended sit on the raised ground with no border.
const TONE_RETIRED = "bg-raised text-text-2";

const ICONS: Partial<Record<AdStatus, IconComponent>> = {
  active: Play,
  scheduled: CalendarDays,
  in_review: Eye,
  rejected: CircleAlert,
  budget_used: ChartNoAxesColumn,
  ended: Check,
  approved: Check,
};

export function AdsStatusBadge({
  status,
  className,
}: {
  status: AdStatus;
  className?: string;
}) {
  const meta = STATUS_META[status];
  const Icon = ICONS[status];
  const retired = status === "budget_used" || status === "ended";
  return (
    <span
      data-status={status}
      className={clsx(
        "inline-flex h-6 items-center gap-1 whitespace-nowrap rounded-pill px-2.5 text-caption font-semibold",
        retired ? TONE_RETIRED : TONE[meta.tone],
        className,
      )}
    >
      {Icon ? <Icon size={14} aria-hidden /> : null}
      {meta.label}
    </span>
  );
}
