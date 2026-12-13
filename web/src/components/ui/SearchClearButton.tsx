"use client";

// The Figma Search Field's Clear control: the designed X that empties a
// search field once it holds text. Search fields are text inputs with
// enterKeyHint="search", never type="search", whose clear glyph is the
// browser's own (scripts/check-boundaries.mjs fails the build on one).
import { IconButton } from "./IconButton";
import clsx from "clsx";
import { X } from "@/components/icons";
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
    <IconButton
      size="sm"
      type="button"
      aria-label={label}
      onClick={onClear}
      tone="muted"
      className={clsx("shrink-0", className)}
    >
      <X size={size} aria-hidden />
    </IconButton>
  );
}
