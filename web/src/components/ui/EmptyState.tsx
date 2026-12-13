// EmptyState — design.md §3/§8.2: pattern-bg illustration + one-line + one
// CTA; contexts feed / vault / orders / explore / notifications (every list
// defines one). The Afrocentric pattern asset (§2) is still a design-prep
// item — until it ships, a low-opacity geometric line pattern stands in.
import { ButtonGroup } from "@/components/ui/ButtonGroup";
import type { ReactNode } from "react";
import clsx from "clsx";
import {
  Bell,
  Camera,
  CircleAlert,
  Home,
  Ruler,
  Search,
  ShoppingBag,
  User,
  type IconComponent,
} from "@/components/icons";
import { Button, ButtonLink } from "./Button";
import { N_ } from "@/i18n/marker";

export type EmptyStateContext =
  | "feed"
  | "vault"
  | "orders"
  | "explore"
  | "notifications"
  | "profile"
  | "notice"
  | "camera-permission";

// Figma masters (54:459): icon, copy and CTA kind per context; primary CTAs
// paint the gradient, recovery/secondary ones stay quiet.
const CONTEXT: Record<
  EmptyStateContext,
  {
    icon: IconComponent;
    line: string;
    /** Absent: the context draws no button unless the screen passes one. */
    cta?: string;
    ctaKind: "primary" | "secondary";
    cta2?: string;
  }
> = {
  feed: {
    icon: Home,
    line: N_("Follow designers to fill your feed"),
    cta: N_("Explore Outfits"),
    ctaKind: "primary",
  },
  vault: {
    icon: Ruler,
    line: N_("No measurements yet — take your first scan"),
    cta: N_("Take Measurement"),
    ctaKind: "primary",
  },
  orders: {
    icon: ShoppingBag,
    line: N_("No orders yet"),
    cta: N_("Discover Designers"),
    ctaKind: "secondary",
  },
  explore: {
    icon: Search,
    line: N_("Nothing matches that search"),
    cta: N_("Clear Search"),
    ctaKind: "secondary",
  },
  notifications: {
    icon: Bell,
    line: N_("You're all caught up"),
    cta: N_("Back to Feed"),
    ctaKind: "secondary",
  },
  // Profile tabs, lists and dialogs: icon, title and one line, no button.
  profile: {
    icon: User,
    line: N_("Nothing here yet"),
    ctaKind: "secondary",
  },
  // A refusal or a missing permission: the screen passes the glyph, the title, the line and the button.
  notice: {
    icon: CircleAlert,
    line: "",
    ctaKind: "primary",
  },
  "camera-permission": {
    icon: Camera,
    line: N_(
      "Camera access is off — enable it in Settings to measure automatically",
    ),
    cta: N_("Open Settings"),
    ctaKind: "primary",
    cta2: N_("Enter Manually Instead"),
  },
};

// Glyphs whose ink weight sits off the centre of their box, nudged up (px at
// the 28px glyph) so the weight, not the box, centres in the disc.
const OPTICAL_NUDGE_Y: Partial<Record<EmptyStateContext, number>> = {
  feed: -2,
  notifications: -1,
};

export interface EmptyStateProps {
  context: EmptyStateContext;
  /** Heading above the line (Figma Empty State title). */
  title?: string;
  /** Override the default one-liner/CTA when a screen specs its own copy. */
  line?: string;
  ctaLabel?: string;
  onCta?: () => void;
  /** camera-permission carries a quiet secondary CTA (98:1274). */
  onSecondaryCta?: () => void;
  /** Icon override (defaults to the context's glyph). */
  icon?: IconComponent;
  /** Button weight override (Figma Feed empty uses the tonal button). */
  tonal?: boolean;
  /** The CTA is a link. */
  ctaHref?: string;
  /** Written as data-testid on the CTA. */
  ctaTestId?: string;
  /** Disc colour: accent (default), neutral (a closed door) or success. */
  tone?: "accent" | "neutral" | "success";
  /** The text sits over a photograph (the Reels pages). */
  onMedia?: boolean;
  /** "status" announces the state when it appears (a list that came back empty). */
  role?: "status";
  /** Heading level; a page that is only this state uses h1. */
  as?: "h1" | "h2";
  /** More below the buttons: another way forward. */
  children?: ReactNode;
  className?: string;
}

const DISC_TONE = {
  accent: "bg-accent-tint text-accent",
  neutral: "bg-raised text-text-2",
  success: "bg-raised text-success",
} as const;

// Figma EmptyState (54:459): a 96px dashed ring on the elevated ground with a
// 40px glyph, 12px gaps, 32px above and below.
const RING_TONE = {
  accent: "bg-bg-elev text-text",
  neutral: "bg-bg-elev text-text-2",
  success: "bg-bg-elev text-success",
} as const;

// Figma "Empty State": 64px accent-tint circle with a violet glyph, a title,
// one muted line, one button.
export function EmptyState({
  context,
  title,
  line,
  ctaLabel,
  onCta,
  onSecondaryCta,
  icon,
  tonal = false,
  ctaHref,
  ctaTestId,
  tone = "accent",
  onMedia = false,
  as: Heading = "h2",
  role,
  children,
  className,
}: EmptyStateProps) {
  const spec = CONTEXT[context];
  const Icon = icon ?? spec.icon;
  const cta = ctaLabel ?? spec.cta;
  // Figma "Empty State" master (284:2072): a 64px disc with a 28px glyph, an
  // 18px medium title, a 280px body; the profile screens draw it.
  const master = context === "profile";
  return (
    <div
      data-context={context}
      role={role}
      className={clsx(
        "flex flex-col items-center text-center",
        "gap-3 px-6 py-8",
        className,
      )}
    >
      <span
        className={clsx(
          "grid place-items-center rounded-pill",
          master
            ? clsx(DISC_TONE[tone], "size-16")
            : clsx(
                "size-24 border-[1.5px] border-dashed",
                onMedia
                  ? "border-on-media/40 bg-transparent text-on-media"
                  : clsx("border-border", RING_TONE[tone]),
              ),
        )}
      >
        <Icon
          size={master ? 28 : 40}
          aria-hidden
          style={
            icon || !OPTICAL_NUDGE_Y[context]
              ? undefined
              : {
                  transform: `translateY(${Math.round(OPTICAL_NUDGE_Y[context]! * (master ? 1 : 1.4))}px)`,
                }
          }
        />
      </span>
      {title ? (
        <Heading
          className={clsx(
            "font-display",
            onMedia ? "text-on-media" : "text-text",
            master
              ? "text-body-lg font-medium leading-[22px]"
              : "text-body-lg font-bold",
          )}
        >
          {title}
        </Heading>
      ) : null}
      <p
        className={clsx(
          master ? "w-[280px] max-w-full leading-[21px]" : "max-w-80",
          "text-balance",
          title
            ? clsx("text-body", onMedia ? "text-on-media-soft" : "text-text-2")
            : "font-display text-body-lg font-bold text-text",
        )}
      >
        {line ?? spec.line}
      </p>
      <ButtonGroup fill>
        {cta && ctaHref ? (
          <ButtonLink
            kind={
              spec.ctaKind === "primary" && !tonal ? "primary" : "secondary"
            }
            size="sm"
            href={ctaHref}
            data-testid={ctaTestId}
            onClick={onCta}
          >
            {cta}
          </ButtonLink>
        ) : cta ? (
          <Button
            kind={
              spec.ctaKind === "primary" && !tonal ? "primary" : "secondary"
            }
            size="sm"
            data-testid={ctaTestId}
            onClick={onCta}
          >
            {cta}
          </Button>
        ) : null}
        {spec.cta2 ? (
          <Button kind="secondary" size="sm" onClick={onSecondaryCta}>
            {spec.cta2}
          </Button>
        ) : null}
      </ButtonGroup>
      {children}
    </div>
  );
}
