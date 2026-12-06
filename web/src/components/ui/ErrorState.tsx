"use client";

// ErrorState — Figma "Error State": a red alert glyph in a raised circle, what
// failed in plain words, one Try Again.
import clsx from "clsx";
import { CircleAlert, type LucideIcon } from "lucide-react";
import { Button } from "./Button";

export function ErrorState({
  title,
  body = "Check your connection and try again.",
  retryLabel = "Try Again",
  icon: Icon = CircleAlert,
  onRetry,
  className,
}: {
  title: string;
  body?: string;
  retryLabel?: string;
  /** Defaults to the alert glyph; Discover's offline state draws a bell. */
  icon?: LucideIcon;
  onRetry: () => void;
  className?: string;
}) {
  return (
    <div
      role="alert"
      data-testid="error-state"
      className={clsx(
        "flex flex-col items-center gap-2 px-8 py-12 text-center",
        className,
      )}
    >
      <span className="mb-1 grid size-[60px] place-items-center rounded-pill bg-raised text-error">
        <Icon size={24} aria-hidden />
      </span>
      <h2 className="font-display text-body-lg font-bold text-text">{title}</h2>
      <p className="max-w-80 text-body text-text-2">{body}</p>
      <Button size="sm" className="mt-2" onClick={onRetry}>
        {retryLabel}
      </Button>
    </div>
  );
}
