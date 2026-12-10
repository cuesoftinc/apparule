"use client";

// The action buttons of the vault dialogs and panels (Figma file A, Web pages
// 07): a filled primary, a soft secondary, a filled danger. Disabled is a
// flat grey fill with grey text, never a faded accent.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { forwardRef, type ButtonHTMLAttributes } from "react";
import { Spinner } from "@/components/ui/Spinner";

export type DialogActionKind = "primary" | "secondary" | "danger";

export interface DialogActionProps extends ButtonHTMLAttributes<HTMLButtonElement> {
  kind?: DialogActionKind;
  loading?: boolean;
  size?: "md" | "lg" | "xl";
}

export const DialogAction = forwardRef<HTMLButtonElement, DialogActionProps>(
  function DialogAction(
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
    const off = disabled || loading;
    return (
      <Pressable
        ref={ref}
        type="button"
        disabled={off}
        aria-busy={loading || undefined}
        className={clsx(
          "inline-flex cursor-pointer items-center justify-center gap-2 whitespace-nowrap rounded-card px-5 text-body font-semibold",
          size === "xl" ? "h-[52px]" : size === "lg" ? "h-[50px]" : "h-11",
          "transition-[background-color,transform] duration-120 ease-standard motion-reduce:transition-none",
          "enabled:active:scale-[0.98] motion-reduce:enabled:active:scale-100",
          "disabled:cursor-not-allowed disabled:bg-border/30 disabled:text-text-2",
          kind === "primary" &&
            "enabled:bg-accent-start enabled:text-on-accent enabled:hover:brightness-95 enabled:active:brightness-90",
          kind === "secondary" &&
            "bg-border/30 text-text enabled:hover:bg-border/50 enabled:active:bg-border/70",
          kind === "danger" &&
            "enabled:bg-error enabled:text-on-accent enabled:hover:brightness-95 enabled:active:brightness-90",
          className,
        )}
        {...rest}
      >
        {loading ? (
          <Spinner
            size={18}
            kind={kind === "secondary" ? "neutral" : "on-accent"}
          />
        ) : (
          children
        )}
      </Pressable>
    );
  },
);
