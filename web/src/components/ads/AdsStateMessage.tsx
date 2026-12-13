"use client";

// The empty, error and no-access messages of the console: a 60 px circle with
// a glyph, a title, one line and one button.
import { ButtonLink } from "@/components/ui/Button";
import clsx from "clsx";
import {
  CircleAlert,
  Lock,
  Megaphone,
  WifiOff,
  type IconComponent,
} from "@/components/icons";
import { Button } from "@/components/ui/Button";

export type AdsStateKind = "empty" | "error" | "offline" | "denied" | "no-post";

const ICON: Record<AdsStateKind, { icon: IconComponent; circle: string }> = {
  empty: { icon: Megaphone, circle: "bg-accent-tint text-accent" },
  "no-post": { icon: Megaphone, circle: "bg-accent-tint text-accent" },
  error: { icon: CircleAlert, circle: "bg-raised text-error" },
  offline: { icon: WifiOff, circle: "bg-raised text-error" },
  denied: { icon: Lock, circle: "bg-accent-tint text-accent" },
};

export function AdsStateMessage({
  kind,
  title,
  body,
  actionLabel,
  onAction,
  actionHref,
  icon,
  className,
  bodyClassName = "max-w-80",
}: {
  kind: AdsStateKind;
  title: string;
  body: string;
  actionLabel?: string;
  onAction?: () => void;
  actionHref?: string;
  /** Replaces the kind's glyph (live and events screens draw their own). */
  icon?: IconComponent;
  className?: string;
  /** The width the body wraps at. */
  bodyClassName?: string;
}) {
  const { icon: kindIcon, circle } = ICON[kind];
  const Icon = icon ?? kindIcon;
  const failing = kind === "error" || kind === "offline";
  return (
    <div
      role={failing ? "alert" : "status"}
      data-state={kind}
      className={clsx(
        "flex flex-col items-center gap-2 px-8 py-12 text-center",
        className,
      )}
    >
      <span
        className={clsx(
          "mb-1 grid size-[60px] place-items-center rounded-pill",
          circle,
        )}
      >
        <Icon size={24} aria-hidden />
      </span>
      <h2 className="text-body-lg font-bold text-text">{title}</h2>
      <p className={clsx("text-body text-text-2", bodyClassName)}>{body}</p>
      {actionLabel && actionHref ? (
        <ButtonLink
          kind="primary"
          size="md"
          href={actionHref}
          className={clsx("mt-2", failing ? "" : "")}
        >
          {actionLabel}
        </ButtonLink>
      ) : null}
      {actionLabel && !actionHref ? (
        <Button
          size="sm"
          kind={failing ? "primary" : "secondary"}
          className="mt-2"
          onClick={onAction}
        >
          {actionLabel}
        </Button>
      ) : null}
    </div>
  );
}
