"use client";

// ErrorState — Figma "Error State": a red alert glyph in a raised circle, what
// failed in plain words, one Try Again. `master` draws the 64px disc, 18px
// title and 44px button of the profile screens' frames.
import clsx from "clsx";
import type { ReactNode } from "react";
import { CircleAlert, type IconComponent } from "@/components/icons";
import { Button } from "./Button";
import { N_ } from "@/i18n/marker";

export function ErrorState({
  title,
  body = N_("Check your connection and try again."),
  retryLabel = N_("Try Again"),
  icon: Icon = CircleAlert,
  onRetry,
  retryTestId,
  master = false,
  fill = false,
  onMedia = false,
  children,
  className,
}: {
  title: string;
  body?: string;
  retryLabel?: string;
  /** Defaults to the alert glyph; Discover's offline state draws a bell. */
  icon?: IconComponent;
  /** Absent where a retry would not help (the screen offers another way in the children). */
  onRetry?: () => void;
  /** Written as data-testid on the retry button. */
  retryTestId?: string;
  master?: boolean;
  /** Fills the pane it sits in and centres on both axes. */
  fill?: boolean;
  /** The text sits over a photograph (the Reels pages). */
  onMedia?: boolean;
  children?: ReactNode;
  className?: string;
}) {
  return (
    <div
      role="alert"
      data-testid="error-state"
      className={clsx(
        "flex flex-col items-center text-center",
        master ? "gap-3 px-6 py-8" : "gap-2 px-8 py-12",
        fill && "flex-1 justify-center py-16!",
        className,
      )}
    >
      <span
        className={clsx(
          "grid place-items-center rounded-pill bg-raised text-error",
          master ? "size-16" : "mb-1 size-[60px]",
        )}
      >
        <Icon size={master ? 28 : 24} aria-hidden />
      </span>
      <h2
        className={clsx(
          "font-display",
          onMedia ? "text-on-media" : "text-text",
          master
            ? "text-body-lg font-medium leading-[22px]"
            : "text-body-lg font-bold",
        )}
      >
        {title}
      </h2>
      <p
        className={clsx(
          "text-body",
          onMedia ? "text-on-media-soft" : "text-text-2",
          master ? "w-[280px] max-w-full leading-[21px]" : "max-w-80",
        )}
      >
        {body}
      </p>
      {!onRetry ? null : master ? (
        <Button
          kind="primary"
          size="md"
          type="button"
          onClick={onRetry}
          data-testid={retryTestId}
          className="mt-1"
        >
          {retryLabel}
        </Button>
      ) : (
        <Button
          size="sm"
          className="mt-2"
          data-testid={retryTestId}
          onClick={onRetry}
        >
          {retryLabel}
        </Button>
      )}
      {children}
    </div>
  );
}
