"use client";

// AppBar — design.md §8.2b: kind root (title/logo + action slot) / sub
// (chevron-left + title + trailing action) / over-media (transparent).
// Row alignment (M-9, ratified 2026-07-22): sub/over-media titles center on
// the FULL bar width — an absolute, full-width, center-aligned text layer
// over the bar, never an in-flow element between the slots (an in-flow
// title grows into a hidden trailing slot and skews off-center — with a
// back-only bar the old layout sat ~22px right of true center).
// Leading/trailing slots stay in-flow at the edges; the title's horizontal
// padding reserves the widest slot. `root` (left wordmark) is exempt.
import { IconButton } from "./IconButton";
import { useHideOnScroll } from "./useHideOnScroll";
import type { ReactNode } from "react";
import clsx from "clsx";
import { ChevronLeft } from "@/components/icons";
import { BrandWordmark } from "./BrandWordmark";
import { useT } from "@/i18n/I18nProvider";

export type AppBarKind = "root" | "sub" | "over-media";

export interface AppBarProps {
  kind?: AppBarKind;
  title?: string;
  /** sub / over-media: chevron-left back action. */
  onBack?: () => void;
  /** Trailing action slot. */
  trailing?: ReactNode;
  className?: string;
}

export function AppBar({
  kind = "root",
  title,
  onBack,
  trailing,
  className,
}: AppBarProps) {
  const t = useT();
  // Root and sub bars slide away on scroll down and return on scroll up; the
  // over-media bar stays over its picture.
  const { barProps } = useHideOnScroll({ disabled: kind === "over-media" });
  return (
    <header
      {...barProps}
      data-kind={kind}
      className={clsx(
        "flex h-14 items-center gap-2 px-4",
        kind === "over-media" ? "relative" : "sticky top-0 z-10",
        kind === "over-media"
          ? // On-media capture/photo chrome — raw white on a scrim is the
            // documented token exception (web-implementation.md §3 note).
            "bg-gradient-to-b from-black/40 to-transparent text-white"
          : "border-b border-border bg-bg text-text",
        className,
      )}
    >
      {kind !== "root" && onBack ? (
        <IconButton
          size="md"
          type="button"
          aria-label={t("Back")}
          onClick={onBack}
          tone={kind === "over-media" ? "bare-media" : "default"}
          className="-ms-2"
        >
          <ChevronLeft size={24} />
        </IconButton>
      ) : null}
      {kind === "root" ? (
        // Figma master (85:994): root paints the wordmark, left.
        <div className="min-w-0 flex-1">
          <BrandWordmark title={title} className="block h-7 w-auto" />
        </div>
      ) : (
        // M-9: the 16px title centers on the full bar width — an absolute
        // layer over the bar (not the between-actions flex remainder).
        // px-14 reserves the widest action slot (44px + bar padding);
        // pointer-events-none keeps the in-flow slots clickable beneath.
        <div
          data-testid="appbar-title"
          className="pointer-events-none absolute inset-x-0 top-0 flex h-full items-center justify-center px-14"
        >
          <span className="truncate text-body-lg font-semibold">{title}</span>
        </div>
      )}
      {trailing ? (
        <div className="ms-auto flex shrink-0 items-center gap-1">
          {trailing}
        </div>
      ) : null}
    </header>
  );
}
