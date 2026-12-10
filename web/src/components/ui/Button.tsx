"use client";

// Button — the one action control. Kinds: primary (filled), secondary
// (outline), tonal (soft fill), text (no chrome), destructive (filled, armed
// confirm surfaces only), danger (outline, error label; row-level destructive).
// Sizes: md 40 px, sm 36 px — never taller (R90). Pressed = overlay tint +
// active scale (reduced-motion safe). Disabled 40%, loading = spinner only.
// Web and app share these kind and size names (web-ui-standard.md).
import { forwardRef, type ButtonHTMLAttributes } from "react";
import clsx from "clsx";
import { Spinner } from "./Spinner";

export type ButtonKind =
  "primary" | "secondary" | "tonal" | "destructive" | "text" | "danger";
export type ButtonSize = "md" | "sm";

export interface ButtonProps extends ButtonHTMLAttributes<HTMLButtonElement> {
  kind?: ButtonKind;
  size?: ButtonSize;
  loading?: boolean;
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
        className={clsx(
          // whitespace-nowrap: pill/button labels never wrap — at narrow
          // widths a wrapped label overflows the fixed-height pill (the
          // 390px comparison-table CTAs were the live repro).
          "inline-flex cursor-pointer items-center justify-center gap-2 whitespace-nowrap rounded-card font-bold",
          "transition-transform duration-120 ease-standard enabled:active:scale-[0.98]",
          "motion-reduce:transition-none motion-reduce:active:scale-100",
          "disabled:opacity-40 disabled:cursor-not-allowed",
          size === "md" ? "h-10 px-4 text-body" : "h-9 px-3 text-caption",
          kind === "primary" &&
            "bg-accent text-on-accent enabled:hover:bg-accent-pressed enabled:active:bg-accent-pressed",
          kind === "tonal" &&
            "bg-raised text-text enabled:hover:bg-hover enabled:active:bg-pressed",
          kind === "secondary" &&
            "border border-border bg-bg-elev text-text enabled:hover:bg-hover enabled:active:bg-pressed",
          kind === "destructive" &&
            "bg-error text-on-accent enabled:active:shadow-[inset_0_0_0_999px_rgba(0,0,0,0.16)]",
          kind === "text" &&
            "text-link underline-offset-2 hover:underline enabled:active:bg-[rgba(128,128,128,0.18)]",
          // Danger-ladder row rung (Figma 501:2): quiet chrome, error label.
          kind === "danger" &&
            "border border-border bg-bg-elev text-error enabled:active:bg-[rgba(128,128,128,0.18)]",
          className,
        )}
        {...rest}
      >
        {loading ? (
          // Figma master: loading swaps the label for a spinner at fixed
          // width (spinner 18 md / 16 sm, on-accent on filled kinds).
          <Spinner
            size={16}
            kind={
              kind === "secondary" ||
              kind === "tonal" ||
              kind === "text" ||
              kind === "danger"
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
