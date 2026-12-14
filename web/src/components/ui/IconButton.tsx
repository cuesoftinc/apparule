"use client";

// IconButton — sizes lg 48 / md 44 hit target / sm 36 · tone sets the colours so no
// screen overrides them: default, muted (secondary glyph), accent (accent
// glyph), danger (error glyph), tint (selected or soft-filled), filled (accent
// fill), media (glass over a photograph), scrim (dark chip over a photograph),
// float (light chip over content), on-media (bare glyph over a photograph),
// bare-media (inherits colour, tints on hover over media). 24px stroke icons.
// iconButtonClass is the one class recipe: Link, Dialog.Close and Pressable
// icon controls take it instead of drawing their own (check:ui-standard fails
// on a hand-built copy).
import { forwardRef, type ButtonHTMLAttributes, type ReactNode } from "react";
import clsx from "clsx";

export type IconButtonTone =
  | "default"
  | "muted"
  | "accent"
  | "danger"
  | "tint"
  | "raised"
  | "filled"
  | "media"
  | "scrim"
  | "float"
  | "inverse"
  | "on-media"
  | "bare-media";

const TONE: Record<IconButtonTone, string> = {
  default: "text-text hover:bg-hover active:bg-pressed",
  muted: "text-text-2 hover:bg-hover active:bg-pressed",
  accent: "text-accent-text hover:bg-hover active:bg-pressed",
  danger: "text-error hover:bg-hover active:bg-pressed",
  raised: "bg-raised text-text hover:bg-hover active:bg-pressed",
  tint: "bg-accent-tint text-accent-text hover:bg-hover active:bg-pressed",
  filled:
    "bg-accent text-on-accent hover:bg-accent-pressed active:bg-accent-pressed",
  media: "bg-white/15 text-white hover:bg-white/25 active:bg-white/35",
  scrim: "bg-black/55 text-white hover:bg-black/70 active:bg-black/80",
  float: "bg-bg-elev/90 text-text shadow-sm hover:bg-bg-elev active:bg-raised",
  inverse:
    "bg-on-media text-immersive hover:bg-on-media-soft active:bg-on-media-soft",
  "on-media":
    "text-on-media hover:bg-on-media/10 active:bg-on-media/20 disabled:hover:bg-transparent",
  "bare-media": "hover:bg-white/15 active:bg-white/25",
};

export type IconButtonSize = "lg" | "md" | "sm";

const SIZE: Record<IconButtonSize, string> = {
  lg: "size-12",
  md: "size-11",
  sm: "size-9",
};

/** The class recipe of every round icon control (button, link or dialog close). */
export function iconButtonClass(
  size: IconButtonSize = "md",
  tone: IconButtonTone = "default",
  className?: string | false | null,
): string {
  return clsx(
    "inline-grid shrink-0 cursor-pointer place-items-center rounded-pill",
    "transition-[transform,opacity,background-color,color] duration-120 ease-standard not-disabled:active:scale-90",
    "motion-reduce:transition-none motion-reduce:active:scale-100",
    "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent",
    "disabled:cursor-not-allowed disabled:opacity-40",
    TONE[tone],
    SIZE[size],
    className,
  );
}

/** A hover-revealed control (a message row's reply and options): shown on row hover or focus, never on touch. */
export const REVEAL_ICON_BUTTON = iconButtonClass(
  "sm",
  "muted",
  "opacity-0 focus-visible:opacity-100 group-hover:opacity-100 [@media(pointer:coarse)]:hidden",
);

export interface IconButtonProps extends ButtonHTMLAttributes<HTMLButtonElement> {
  size?: IconButtonSize;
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
        className={iconButtonClass(size, tone, className)}
        {...rest}
      >
        {children}
      </button>
    );
  },
);
