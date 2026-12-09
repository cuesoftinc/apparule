"use client";

// Chip — design.md §8.2 (Pill/Chip atom): kind default / selected /
// removable. Removable renders a trailing ✕ affordance (filter chips, tags).
import { type ButtonHTMLAttributes } from "react";
import clsx from "clsx";
import { X } from "lucide-react";
import { useT } from "@/i18n/I18nProvider";

export type ChipKind = "default" | "selected" | "removable";

export interface ChipProps extends Omit<
  ButtonHTMLAttributes<HTMLButtonElement>,
  "onSelect"
> {
  kind?: ChipKind;
  label: string;
  /** Removable chips call this from the ✕ affordance. */
  onRemove?: () => void;
}

// Figma master (48:1065): 12px semibold label; selected = accent fill. whitespace-nowrap: a chip
// is a fixed-height pill — wrapped labels clip out of it in constrained
// rows (walkthrough mini-screens).
const PILL_CLASSES = [
  "inline-flex h-8 items-center gap-1.5 whitespace-nowrap rounded-pill border px-3 text-micro font-semibold",
  "transition-[color,background-color,border-color,transform] duration-120 ease-standard motion-reduce:transition-none",
];

export function Chip({
  kind = "default",
  label,
  onRemove,
  className,
  disabled,
  ...rest
}: ChipProps) {
  const t = useT();
  if (kind === "removable") {
    // Removable = two REAL buttons in a pill container — a button may not
    // own interactive descendants, and the ✕ must be keyboard-reachable
    // (semantic canon; formerly a tabIndex=-1 span[role=button] inside the
    // chip button). `disabled` gates BOTH buttons — the ✕ must not stay
    // clickable (mouse or keyboard) when the chip itself is disabled.
    return (
      <span
        data-kind="removable"
        className={clsx(
          PILL_CLASSES,
          "border-border bg-bg-elev text-text",
          className,
        )}
      >
        <button
          type="button"
          data-kind={kind}
          disabled={disabled}
          className="inline-flex items-center whitespace-nowrap disabled:cursor-not-allowed disabled:opacity-40"
          {...rest}
        >
          {label}
        </button>
        <button
          type="button"
          aria-label={t("Remove {label}", { label: label })}
          disabled={disabled}
          onClick={(e) => {
            e.stopPropagation();
            if (disabled) return;
            onRemove?.();
          }}
          className="-me-1 grid size-4 place-items-center rounded-pill text-text-2 hover:text-text disabled:cursor-not-allowed disabled:opacity-40"
        >
          <X size={14} strokeWidth={2.5} />
        </button>
      </span>
    );
  }
  return (
    <button
      type="button"
      data-kind={kind}
      aria-pressed={kind === "selected" || undefined}
      disabled={disabled}
      className={clsx(
        PILL_CLASSES,
        kind === "selected"
          ? "border-transparent bg-accent text-on-accent hover:bg-accent-pressed active:bg-accent-pressed active:scale-[0.98] motion-reduce:active:scale-100"
          : "border-border bg-bg-elev text-text hover:bg-hover active:bg-pressed",
        "cursor-pointer",
        "disabled:cursor-not-allowed disabled:opacity-40",
        className,
      )}
      {...rest}
    >
      <span>{label}</span>
    </button>
  );
}
