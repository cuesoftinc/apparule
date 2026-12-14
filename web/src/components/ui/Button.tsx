"use client";

// Button — the one action control. Kinds: primary (filled, one per group),
// secondary (outline), ghost (no chrome), destructive (filled, armed confirm
// surfaces only), quietDanger (outline, error label; row-level destructive),
// tonal (Instagram's grey button: field grey, no border; Edit Profile).
// Sizes: md 44 px, sm 36 px — never taller (R90). Pressed = overlay tint +
// active scale (reduced-motion safe). Disabled 40%, loading = spinner only.
// Web and app share these kind and size names (web-ui-standard.md).
import {
  forwardRef,
  type ButtonHTMLAttributes,
  type ComponentProps,
} from "react";
import Link from "next/link";
import clsx from "clsx";
import { Spinner } from "./Spinner";

export type ButtonKind =
  "primary" | "secondary" | "ghost" | "destructive" | "quietDanger" | "tonal";
export type ButtonSize = "md" | "sm";

export interface ButtonProps extends ButtonHTMLAttributes<HTMLButtonElement> {
  kind?: ButtonKind;
  size?: ButtonSize;
  loading?: boolean;
}

/** The Button look, shared by Button and ButtonLink. */
export function buttonClasses(kind: ButtonKind, size: ButtonSize): string {
  return clsx(
    // whitespace-nowrap: pill/button labels never wrap — at narrow
    // widths a wrapped label overflows the fixed-height pill (the
    // 390px comparison-table CTAs were the live repro).
    "inline-flex cursor-pointer items-center justify-center gap-2 whitespace-nowrap rounded-card font-semibold",
    "transition-transform duration-120 ease-standard not-disabled:active:scale-[0.98]",
    "motion-reduce:transition-none motion-reduce:active:scale-100",
    "disabled:opacity-40 disabled:cursor-not-allowed",
    size === "md"
      ? "h-11 min-h-11 px-4 text-body"
      : "h-9 min-h-9 px-3 text-caption",
    kind === "primary" &&
      "bg-accent text-on-accent not-disabled:hover:bg-accent-pressed not-disabled:active:bg-accent-pressed",
    kind === "secondary" &&
      "border border-border bg-bg-elev text-text not-disabled:hover:bg-hover not-disabled:active:bg-pressed",
    kind === "tonal" &&
      "ap-field-fill text-text not-disabled:hover:brightness-95 not-disabled:active:brightness-90",
    kind === "destructive" &&
      "bg-error text-on-accent not-disabled:hover:brightness-90 not-disabled:active:shadow-[inset_0_0_0_999px_rgba(0,0,0,0.16)]",
    kind === "ghost" &&
      "text-link underline-offset-2 hover:underline not-disabled:active:bg-pressed",
    // Danger-ladder row rung (Figma 501:2): quiet chrome, error label.
    kind === "quietDanger" &&
      "border border-border bg-bg-elev text-error not-disabled:hover:bg-hover not-disabled:active:bg-pressed",
  );
}

export const Button = forwardRef<HTMLButtonElement, ButtonProps>(
  function Button(
    {
      kind = "primary",
      size = "md",
      loading = false,
      disabled,
      className,
      children,
      ...rest
    },
    ref,
  ) {
    const isDisabled = disabled || loading;
    return (
      <button
        ref={ref}
        type="button"
        disabled={isDisabled}
        aria-busy={loading || undefined}
        data-kind={kind}
        data-size={size}
        className={clsx(buttonClasses(kind, size), className)}
        {...rest}
      >
        {loading ? (
          // Figma master: loading swaps the label for a spinner at fixed
          // width (spinner 18 md / 16 sm, on-accent on filled kinds).
          <Spinner
            size={16}
            kind={
              kind === "secondary" || kind === "ghost" || kind === "quietDanger"
                ? "neutral"
                : "on-accent"
            }
          />
        ) : (
          children
        )}
      </button>
    );
  },
);

export interface ButtonLinkProps extends Omit<
  ComponentProps<typeof Link>,
  "className"
> {
  kind?: ButtonKind;
  size?: ButtonSize;
  className?: string;
}

/** A navigation link drawn as a Button (same kinds and sizes). */
export function ButtonLink({
  kind = "primary",
  size = "md",
  className,
  ...rest
}: ButtonLinkProps) {
  return (
    <Link
      data-kind={kind}
      data-size={size}
      className={clsx(buttonClasses(kind, size), className)}
      {...rest}
    />
  );
}
