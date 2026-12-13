"use client";

// Empty, error and no-access panels of the moderation and review screens
// (Figma Web 12): a 64 px disc with a glyph, a display-face title, one line
// and an optional button.
import clsx from "clsx";
import {
  CircleAlert,
  Lock,
  Shield,
  type IconComponent,
} from "@/components/icons";
import type { ReactNode } from "react";
import { Button } from "@/components/ui/Button";

export type StatePanelKind = "empty" | "error" | "denied";

const GLYPH: Record<StatePanelKind, { icon: IconComponent; disc: string }> = {
  empty: { icon: Shield, disc: "bg-accent-tint text-accent" },
  error: { icon: CircleAlert, disc: "bg-raised text-error" },
  denied: { icon: Lock, disc: "bg-accent-tint text-accent" },
};

export interface StatePanelProps {
  kind: StatePanelKind;
  title: string;
  body: string;
  /** Overrides the kind's glyph (the moderation no-access panel is a shield). */
  icon?: IconComponent;
  actionLabel?: string;
  onAction?: () => void;
  actionKind?: "primary" | "tonal";
  children?: ReactNode;
  className?: string;
}

export function StatePanel({
  kind,
  title,
  body,
  icon,
  actionLabel,
  onAction,
  actionKind = "primary",
  children,
  className,
}: StatePanelProps) {
  const { icon: Glyph, disc } = GLYPH[kind];
  const Icon = icon ?? Glyph;
  return (
    <div
      role={kind === "error" ? "alert" : "status"}
      data-state={kind}
      className={clsx(
        "flex flex-col items-center px-page text-center",
        className,
      )}
    >
      <span
        className={clsx("grid size-16 place-items-center rounded-pill", disc)}
      >
        <Icon size={24} aria-hidden />
      </span>
      <h2 className="pt-3 font-display text-body-lg font-semibold text-text">
        {title}
      </h2>
      <p className="max-w-[260px] pt-2 text-body text-text-2">{body}</p>
      {actionLabel ? (
        <Button
          size="sm"
          kind={actionKind === "primary" ? "primary" : "secondary"}
          className="mt-3 min-w-40"
          onClick={onAction}
        >
          {actionLabel}
        </Button>
      ) : null}
      {children}
    </div>
  );
}
