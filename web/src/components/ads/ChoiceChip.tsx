"use client";

// Choice Chip (Figma): a pill that picks a filter, a placement, a style tag
// or a duration. Selected is the violet fill.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import type { ButtonHTMLAttributes } from "react";

export function ChoiceChip({
  label,
  selected,
  className,
  ...rest
}: {
  label: string;
  selected: boolean;
} & Omit<ButtonHTMLAttributes<HTMLButtonElement>, "children">) {
  return (
    <Pressable
      type="button"
      aria-pressed={selected}
      data-selected={selected || undefined}
      className={clsx(
        "inline-flex h-8 cursor-pointer items-center whitespace-nowrap rounded-pill border px-3.5 text-caption font-semibold",
        "transition-[color,background-color,border-color,transform] duration-120 ease-standard motion-reduce:transition-none",
        "disabled:cursor-not-allowed disabled:opacity-40",
        selected
          ? "border-transparent bg-accent text-on-accent hover:bg-accent-pressed active:bg-accent-pressed active:scale-[0.98] motion-reduce:active:scale-100"
          : "border-border bg-bg text-text hover:bg-hover active:bg-pressed",
        className,
      )}
      {...rest}
    >
      {label}
    </Pressable>
  );
}
