"use client";

// Status Badge (Figma): a pill with the campaign's status and its glyph.
import { PillBadge, type PillTone } from "@/components/ui/StatusPill";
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

const TONE: Record<AdStatusTone, PillTone> = {
  success: "success",
  accent: "accent",
  warn: "warn",
  error: "error",
  neutral: "outline",
};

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
    <PillBadge
      data-status={status}
      tone={retired ? "neutral" : TONE[meta.tone]}
      icon={Icon}
      className={className}
    >
      {meta.label}
    </PillBadge>
  );
}
