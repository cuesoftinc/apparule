"use client";

// The Figma Search Field's Clear control: the designed X that empties a
// search field once it holds text. Search fields are text inputs with
// enterKeyHint="search", never type="search", whose clear glyph is the
// browser's own (scripts/check-boundaries.mjs fails the build on one).
import { Pressable } from "./Pressable";
import clsx from "clsx";
import { X } from "lucide-react";
import { N_ } from "@/i18n/marker";

export function SearchClearButton({
  onClear,
  label = N_("Clear search"),
  size = 20,
  className,
}: {
  onClear: () => void;
  label?: string;
  size?: number;
  className?: string;
}) {
  return (
    <Pressable
      type="button"
      aria-label={label}
      onClick={onClear}
      className={clsx(
        "grid size-9 shrink-0 cursor-pointer place-items-center rounded-pill text-text-2 transition-colors duration-120 ease-standard hover:bg-hover hover:text-text active:bg-pressed motion-reduce:transition-none",
        className,
      )}
    >
      <X size={size} aria-hidden />
    </Pressable>
  );
}
