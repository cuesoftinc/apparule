"use client";

// The state message of a creator dialog: a 62 px circle with a glyph, a
// title, one line and one button (camera trouble, no access, a refusal).
import { ButtonLink } from "@/components/ui/Button";
import clsx from "clsx";
import type { ReactNode } from "react";
import {
  Camera,
  CircleAlert,
  Lock,
  type IconComponent,
} from "@/components/icons";
import { Button } from "@/components/ui/Button";

export type CreatorStateKind = "error" | "camera" | "locked";

const ICONS: Record<CreatorStateKind, { icon: IconComponent; tone: string }> = {
  error: { icon: CircleAlert, tone: "bg-raised text-error" },
  camera: { icon: Camera, tone: "bg-accent-tint text-accent" },
  locked: { icon: Lock, tone: "bg-accent-tint text-accent" },
};

export function CreatorState({
  kind,
  title,
  body,
  actionLabel,
  onAction,
  actionHref,
  primary,
  state,
  icon,
  actionTestId,
  className,
  actionClassName,
  children,
}: {
  kind: CreatorStateKind;
  title: string;
  body: string;
  /** None where the state has no action of its own (the children carry them). */
  actionLabel?: string;
  onAction?: () => void;
  actionHref?: string;
  /** The violet button: for a retry; a plain choice stays tonal. */
  primary?: boolean;
  /** Which state a test or a picture is looking at. */
  state: string;
  /** A glyph other than the kind's own. */
  icon?: IconComponent;
  actionTestId?: string;
  className?: string;
  /** Sizes the action when its children stack other buttons under it. */
  actionClassName?: string;
  /** More below the action: another way forward. */
  children?: ReactNode;
}) {
  const { icon: KindIcon, tone } = ICONS[kind];
  const Icon = icon ?? KindIcon;
  return (
    <div
      role={kind === "error" ? "alert" : "status"}
      data-state={state}
      className={clsx(
        "flex flex-col items-center gap-2 px-6 text-center",
        className ?? "py-18",
      )}
    >
      <span
        className={clsx(
          "mb-1 grid size-[62px] place-items-center rounded-pill",
          tone,
        )}
      >
        <Icon size={24} aria-hidden />
      </span>
      <h2 className="font-display text-body-lg font-semibold text-text">
        {title}
      </h2>
      <p className="max-w-[290px] text-body text-text-2">{body}</p>
      {!actionLabel ? null : actionHref ? (
        <ButtonLink
          kind="primary"
          size="md"
          href={actionHref}
          data-testid={actionTestId}
          onClick={onAction}
          className={clsx("mt-2", primary ? "" : "")}
        >
          {actionLabel}
        </ButtonLink>
      ) : (
        <Button
          kind={primary ? "primary" : "secondary"}
          size="sm"
          className={clsx("mt-2 min-w-40", actionClassName)}
          data-testid={actionTestId}
          onClick={onAction}
        >
          {actionLabel}
        </Button>
      )}
      {children}
    </div>
  );
}
