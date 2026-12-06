// EmptyState — design.md §3/§8.2: pattern-bg illustration + one-line + one
// CTA; contexts feed / vault / orders / explore / notifications (every list
// defines one). The Afrocentric pattern asset (§2) is still a design-prep
// item — until it ships, a low-opacity geometric line pattern stands in.
import clsx from "clsx";
import {
  Bell,
  Camera,
  Home,
  Package,
  Ruler,
  Search,
  User,
  type LucideIcon,
} from "lucide-react";
import { Button } from "./Button";

export type EmptyStateContext =
  | "feed"
  | "vault"
  | "orders"
  | "explore"
  | "notifications"
  | "profile"
  | "camera-permission";

// Figma masters (54:459): icon, copy and CTA kind per context; primary CTAs
// paint the gradient, recovery/secondary ones stay quiet.
const CONTEXT: Record<
  EmptyStateContext,
  {
    icon: LucideIcon;
    line: string;
    /** Absent: the context draws no button unless the screen passes one. */
    cta?: string;
    ctaKind: "gradient-primary" | "quiet";
    cta2?: string;
  }
> = {
  feed: {
    icon: Home,
    line: "Follow designers to fill your feed",
    cta: "Explore outfits",
    ctaKind: "gradient-primary",
  },
  vault: {
    icon: Ruler,
    line: "No measurements yet — take your first scan",
    cta: "Take measurement",
    ctaKind: "gradient-primary",
  },
  orders: {
    icon: Package,
    line: "No orders yet",
    cta: "Discover designers",
    ctaKind: "quiet",
  },
  explore: {
    icon: Search,
    line: "Nothing matches that search",
    cta: "Clear search",
    ctaKind: "quiet",
  },
  notifications: {
    icon: Bell,
    line: "You're all caught up",
    cta: "Back to feed",
    ctaKind: "quiet",
  },
  // Profile tabs, lists and dialogs: icon, title and one line, no button.
  profile: {
    icon: User,
    line: "Nothing here yet",
    ctaKind: "quiet",
  },
  "camera-permission": {
    icon: Camera,
    line: "Camera access is off — enable it in Settings to measure automatically",
    cta: "Open Settings",
    ctaKind: "gradient-primary",
    cta2: "Enter manually instead",
  },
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
  icon?: LucideIcon;
  /** Button weight override (Figma Feed empty uses the tonal button). */
  tonal?: boolean;
  className?: string;
}

// Figma "Empty State": 60px accent-tint circle with a violet glyph, a title,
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
  className,
}: EmptyStateProps) {
  const spec = CONTEXT[context];
  const Icon = icon ?? spec.icon;
  const cta = ctaLabel ?? spec.cta;
  return (
    <div
      data-context={context}
      className={clsx(
        "flex flex-col items-center gap-2 px-8 py-12 text-center",
        className,
      )}
    >
      <span className="mb-1 grid size-[60px] place-items-center rounded-pill bg-accent-tint text-accent">
        <Icon size={24} aria-hidden />
      </span>
      {title ? (
        <h2 className="font-display text-body-lg font-bold text-text">
          {title}
        </h2>
      ) : null}
      <p
        className={clsx(
          "max-w-80 text-text-2",
          title ? "text-body" : "font-display text-body-lg font-bold text-text",
        )}
      >
        {line ?? spec.line}
      </p>
      {cta ? (
        <Button
          kind={
            spec.ctaKind === "gradient-primary" && !tonal
              ? "gradient-primary"
              : "tonal"
          }
          size="sm"
          onClick={onCta}
          className="mt-2"
        >
          {cta}
        </Button>
      ) : null}
      {spec.cta2 ? (
        <Button kind="tonal" size="sm" onClick={onSecondaryCta}>
          {spec.cta2}
        </Button>
      ) : null}
    </div>
  );
}
