"use client";

// The state message of a creator dialog: a 62 px circle with a glyph, a
// title, one line and one button (camera trouble, no access, a refusal).
import clsx from "clsx";
import { Camera, CircleAlert, Lock, type LucideIcon } from "lucide-react";
import Link from "next/link";
import type { ComponentType } from "react";
import { Button } from "@/components/ui/Button";

export type CreatorStateKind = "error" | "camera" | "locked";

const ICONS: Record<CreatorStateKind, { icon: LucideIcon; tone: string }> = {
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
}: {
  kind: CreatorStateKind;
  title: string;
  body: string;
  actionLabel: string;
  onAction?: () => void;
  actionHref?: string;
  /** The violet button: for a retry; a plain choice stays tonal. */
  primary?: boolean;
  /** Which state a test or a picture is looking at. */
  state: string;
  /** A glyph other than the kind's own. */
  icon?: ComponentType<{ size?: number; "aria-hidden"?: boolean }>;
  actionTestId?: string;
  className?: string;
}) {
  const { icon: KindIcon, tone } = ICONS[kind];
  const Icon = icon ?? KindIcon;
  return (
    <div
      role={kind === "error" ? "alert" : "status"}
      data-state={state}
      className={clsx(
        "flex flex-col items-center gap-2 px-6 text-center",
        className ?? "py-[70px]",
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
      {actionHref ? (
        <Link
          href={actionHref}
          data-testid={actionTestId}
          onClick={onAction}
          className={clsx(
            "mt-2 inline-flex h-11 cursor-pointer items-center justify-center rounded-card px-5 text-[15px] font-bold transition-[color,background-color,border-color,transform] duration-120 ease-standard motion-reduce:transition-none",
            primary
              ? "bg-accent text-on-accent hover:bg-accent-pressed active:bg-accent-pressed active:scale-[0.98] motion-reduce:active:scale-100"
              : "bg-raised text-text hover:bg-hover active:bg-pressed",
          )}
        >
          {actionLabel}
        </Link>
      ) : (
        <Button
          kind={primary ? "gradient-primary" : "tonal"}
          size="sm"
          className="mt-2 h-11 min-w-[156px]"
          data-testid={actionTestId}
          onClick={onAction}
        >
          {actionLabel}
        </Button>
      )}
    </div>
  );
}
