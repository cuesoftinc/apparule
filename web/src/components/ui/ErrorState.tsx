"use client";

// ErrorState — Figma "Error State": a red alert glyph in a raised circle, what
// failed in plain words, one Try Again. `master` draws the 64px disc, 18px
// title and 44px button of the profile screens' frames.
import { Pressable } from "./Pressable";
import clsx from "clsx";
import { CircleAlert, type LucideIcon } from "lucide-react";
import { Button } from "./Button";
import { N_ } from "@/i18n/marker";

export function ErrorState({
  title,
  body = N_("Check your connection and try again."),
  retryLabel = N_("Try Again"),
  icon: Icon = CircleAlert,
  onRetry,
  master = false,
  className,
}: {
  title: string;
  body?: string;
  retryLabel?: string;
  /** Defaults to the alert glyph; Discover's offline state draws a bell. */
  icon?: LucideIcon;
  onRetry: () => void;
  master?: boolean;
  className?: string;
}) {
  return (
    <div
      role="alert"
      data-testid="error-state"
      className={clsx(
        "flex flex-col items-center text-center",
        master ? "gap-3 px-6 py-8" : "gap-2 px-8 py-12",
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
          "font-display text-text",
          master
            ? "text-[18px] font-medium leading-[22px]"
            : "text-body-lg font-bold",
        )}
      >
        {title}
      </h2>
      <p
        className={clsx(
          "text-body text-text-2",
          master ? "w-[280px] max-w-full leading-[21px]" : "max-w-80",
        )}
      >
        {body}
      </p>
      {master ? (
        <Pressable
          type="button"
          onClick={onRetry}
          className="mt-1 h-11 min-w-40 whitespace-nowrap rounded-card bg-accent px-6 text-[15px] font-bold leading-5 text-on-accent transition-[background-color,transform] duration-120 ease-standard hover:bg-accent-pressed active:scale-[0.98] active:bg-accent-pressed motion-reduce:transition-none motion-reduce:active:scale-100"
        >
          {retryLabel}
        </Pressable>
      ) : (
        <Button size="sm" className="mt-2" onClick={onRetry}>
          {retryLabel}
        </Button>
      )}
    </div>
  );
}
