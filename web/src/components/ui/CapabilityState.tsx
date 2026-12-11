"use client";

// CapabilityState + CapabilityGate: the quiet state of a screen whose part this
// deployment does not run (GET /api/v1/capabilities). It is the console's own
// state message (a 60 px circle with a glyph, a title, one line, one button),
// worded as a plain fact with no promise of a date.
import {
  Clapperboard,
  Image as ImageIcon,
  Megaphone,
  Newspaper,
  Radio,
  SquarePlay,
} from "lucide-react";
import type { LucideIcon } from "lucide-react";
import type { ReactNode } from "react";
import { AdsStateMessage } from "@/components/ads/AdsStateMessage";
import { useCapability } from "@/controllers/use-capabilities";
import {
  CAPABILITY_COPY,
  type CapabilityName,
} from "@/models/entities/capabilities";
import { N_ } from "@/i18n/marker";

type Shown = keyof typeof CAPABILITY_COPY;

const ICONS: Record<Shown, LucideIcon> = {
  uploads_images: ImageIcon,
  uploads_video: Clapperboard,
  reels: SquarePlay,
  live: Radio,
  ads_media: Megaphone,
  press_buyers: Newspaper,
};

export function CapabilityState({
  name,
  className,
  actionHref = "/dashboard",
  actionLabel = N_("Back to Home"),
}: {
  name: Shown;
  className?: string;
  actionHref?: string;
  actionLabel?: string;
}) {
  const { title, body } = CAPABILITY_COPY[name];
  return (
    <AdsStateMessage
      kind="empty"
      icon={ICONS[name]}
      title={title}
      body={body}
      actionLabel={actionLabel}
      actionHref={actionHref}
      className={className ?? "py-24"}
    />
  );
}

/** Draws its children where the deployment runs the part, the quiet state where it does not. */
export function CapabilityGate({
  capability,
  children,
  fallback,
}: {
  capability: Exclude<CapabilityName, "realtime">;
  children: ReactNode;
  fallback?: ReactNode;
}) {
  const on = useCapability(capability);
  if (on) return <>{children}</>;
  return <>{fallback ?? <CapabilityState name={capability} />}</>;
}
