"use client";

// IconButton — sizes md 44 hit target / sm 36 · tone sets the colours so no
// screen overrides them: default, muted (secondary glyph), accent (accent
// glyph), tint (selected or soft-filled), filled (accent fill), media (glass
// over a photograph), scrim (dark chip over a photograph), float (light chip
// over content), bare-media (inherits colour, tints on hover over media).
// 24px stroke icons.
import { forwardRef, type ButtonHTMLAttributes, type ReactNode } from "react";
import clsx from "clsx";

export type IconButtonTone =
  | "default"
  | "muted"
  | "accent"
  | "tint"
  | "raised"
  | "filled"
  | "media"
  | "scrim"
  | "float"
  | "bare-media";

const TONE: Record<IconButtonTone, string> = {
  default: "text-text hover:bg-hover active:bg-pressed",
  muted: "text-text-2 hover:bg-hover active:bg-pressed",
  accent: "text-accent-text hover:bg-hover active:bg-pressed",
  raised: "bg-raised text-text hover:bg-hover active:bg-pressed",
  tint: "bg-accent-tint text-accent-text hover:bg-hover active:bg-pressed",
  filled:
    "bg-accent text-on-accent hover:bg-accent-pressed active:bg-accent-pressed",
  media: "bg-white/15 text-white hover:bg-white/25 active:bg-white/35",
  scrim: "bg-black/55 text-white hover:bg-black/70 active:bg-black/80",
  float: "bg-bg-elev/90 text-text shadow-sm hover:bg-bg-elev active:bg-raised",
  "bare-media": "hover:bg-white/15 active:bg-white/25",
};

export interface IconButtonProps extends ButtonHTMLAttributes<HTMLButtonElement> {
  size?: "md" | "sm";
  tone?: IconButtonTone;
  /** Accessible name — icon-only buttons must label themselves. */
  "aria-label": string;
  children: ReactNode;
}

export const IconButton = forwardRef<HTMLButtonElement, IconButtonProps>(
  function IconButton(
    { size = "md", tone = "default", className, children, ...rest },
    ref,
  ) {
    return (
      <button
        ref={ref}
        type="button"
        data-size={size}
        data-tone={tone}
        className={clsx(
          "inline-grid cursor-pointer place-items-center rounded-pill",
          "transition-transform duration-120 ease-standard not-disabled:active:scale-90",
          "motion-reduce:transition-none motion-reduce:active:scale-100",
          "disabled:cursor-not-allowed disabled:opacity-40",
          TONE[tone],
          size === "md" ? "size-11" : "size-9",
          className,
        )}
        {...rest}
      >
        {children}
      </button>
    );
  },
);
