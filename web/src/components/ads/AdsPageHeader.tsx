"use client";

// The console's page header on the desktop scaffold: one header element at
// every width. Under 744 it is the phone's Web Page Header (back on the
// left, the title centred, one action on the right); from 744 the title is
// Title/24 left at the content edge, the back arrow before it (every
// console screen is a drill-in from the profile or the ads manager) and the
// actions on the right. `wideActions` only show from 744 (the phone keeps
// those controls in the page itself). From 744 the arrow's glyph, not its
// 40 px hit area, starts the row on the content edge.
import Link from "next/link";
import { ChevronLeft } from "@/components/icons";
import type { ReactNode } from "react";
import clsx from "clsx";

export function AdsPageHeader({
  title,
  backHref,
  backLabel,
  action,
  wideActions,
  hideBackFrom,
  headingLevel = 1,
  className,
}: {
  title: string;
  backHref: string;
  backLabel: string;
  action?: ReactNode;
  wideActions?: ReactNode;
  /**
   * Where the back arrow stops showing: "md" from 744 (the page is a
   * destination), "split" from 880 (a pane with its list beside it).
   */
  hideBackFrom?: "md" | "split";
  headingLevel?: 1 | 2;
  className?: string;
}) {
  const Heading = headingLevel === 1 ? "h1" : "h2";
  return (
    <header
      data-page-header={headingLevel === 1 ? "" : undefined}
      className={clsx(
        "grid h-[76px] shrink-0 grid-cols-[1fr_auto_1fr] items-center pt-4",
        "md:flex md:h-auto md:min-h-10 md:gap-3 md:pt-0",
        className,
      )}
    >
      <Link
        href={backHref}
        aria-label={backLabel}
        className={clsx(
          "grid size-10 shrink-0 cursor-pointer place-items-center rounded-pill text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent motion-reduce:transition-none md:-ms-4",
          hideBackFrom === "md" && "md:hidden",
          hideBackFrom === "split" && "min-[880px]:hidden",
        )}
      >
        <ChevronLeft size={24} aria-hidden />
      </Link>
      <Heading
        className={clsx(
          "text-body-lg font-bold text-text md:min-w-0 md:flex-1 md:truncate md:font-display md:font-semibold",
          // a pane alone on its route under 880 is the page: Title/24
          headingLevel === 1
            ? "md:text-title-lg"
            : "md:text-title-lg min-[880px]:text-title",
        )}
      >
        {title}
      </Heading>
      <div className="flex items-center justify-self-end md:shrink-0 md:gap-2">
        {wideActions ? (
          <div className="hidden items-center gap-2 md:flex">{wideActions}</div>
        ) : null}
        {action}
      </div>
    </header>
  );
}
