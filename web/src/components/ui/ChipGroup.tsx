"use client";

// ChipGroup — a row of filter Chips: one is selected, a click selects another.
// Events, Fashion Weeks and Runways draw their filter rows with it; each passes
// its own options and how a chosen value is told apart.
import clsx from "clsx";
import { Chip } from "./Chip";

export interface ChipOption<T> {
  key: string;
  label: string;
  value: T;
}

export interface ChipGroupProps<T> {
  /** The group's accessible name. */
  label: string;
  options: readonly ChipOption<T>[];
  isSelected: (value: T) => boolean;
  onSelect: (value: T) => void;
  /** The list is loading: the chips stay in place and ignore clicks. */
  disabled?: boolean;
  className?: string;
}

export function ChipGroup<T>({
  label,
  options,
  isSelected,
  onSelect,
  disabled,
  className,
}: ChipGroupProps<T>) {
  return (
    <div
      role="group"
      aria-label={label}
      className={clsx(
        "flex gap-2 overflow-x-auto [scrollbar-width:none]",
        className,
      )}
    >
      {options.map((o) => (
        <Chip
          key={o.key}
          label={o.label}
          aria-disabled={disabled || undefined}
          tabIndex={disabled ? -1 : undefined}
          className={disabled ? "pointer-events-none" : undefined}
          kind={isSelected(o.value) ? "selected" : "default"}
          onClick={() => onSelect(o.value)}
        />
      ))}
    </div>
  );
}
