"use client";

// The settings pane header for the money panes (Earnings, Payout Account,
// Become a Designer) on the desktop scaffold: one header element at every
// width. Under 744 it is PaneHeader's phone header (the title centred, the
// back arrow on the left); from 744 the title is Title/20 left-aligned at
// the pane's content edge, and the back arrow shows only while the list is
// not beside the pane (under 880). A variant beside PaneHeader so the rest
// of Settings keeps its own header until its lane moves it.
import clsx from "clsx";
import { ChevronLeft } from "lucide-react";

export function WidePaneHeader({
  title,
  onBack,
  backLabel = "Back",
}: {
  title: string;
  onBack: () => void;
  backLabel?: string;
}) {
  return (
    <header
      data-pane-header=""
      className="relative flex h-[67px] shrink-0 items-end justify-center px-4 pb-2.5 md:h-auto md:min-h-10 md:items-center md:justify-start md:gap-3 md:pb-0 md:pt-6 lg:pt-8"
    >
      <button
        type="button"
        onClick={onBack}
        aria-label={backLabel}
        className={clsx(
          "absolute left-3 top-[26px] grid size-10 shrink-0 cursor-pointer place-items-center rounded-pill text-text",
          "transition-colors duration-120 ease-standard hover:bg-text/5 active:bg-text/10 motion-reduce:transition-none",
          "md:static md:-ml-2 min-[880px]:hidden",
        )}
      >
        <ChevronLeft size={24} aria-hidden />
      </button>
      <h1 className="truncate text-body-lg font-semibold text-text md:min-w-0 md:flex-1 md:font-display md:text-title">
        {title}
      </h1>
    </header>
  );
}
