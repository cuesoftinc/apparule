"use client";

// The desktop page scaffold: one recipe every dashboard page uses from 744
// (md) up, so no page is a phone screen centred in a wide window; under 744
// the phone layout is left exactly as the page draws it.
//
//   <AppPage>                     outer margins and the content column
//     <PageHeader title actions back phoneBack />
//     <PageToolbar>tabs, filters</PageToolbar>      optional
//     <PageBody>the content</PageBody>              or <PageState> instead
//   </AppPage>
//
// Content column: the room beside the 72 px rail less the outer margins,
// at most 1200 px, centred: margins 32 px at md (744 to 1023), 40 at lg
// (1024 to 1279), 48 from xl (1280); so 608 at 744, 698 at 834, 872 at
// 1024, 1112 at 1280 and 1200 at 1440. Vertical rhythm: 24 px above the
// header at md, 32 from lg; header row 40; 16 to the toolbar; 24 to the
// body; 48 below. Title: Title/24, left-aligned at the content edge; a back
// arrow only on a drill-in page (`back`), never on a destination the rail
// opens, its visible glyph (not its 40 px hit area) on the content edge;
// `phoneBack` draws the phone header's arrow under 744 only.
// States: empty, error, no-access and a spinner load sit in <PageState>,
// which fills the space left under the header and toolbar and centres its
// one child on both axes; skeleton loads mirror the loaded layout in
// <PageBody> instead. Split pages (a list beside an open pane) split from
// 880 px, as Orders, Settings and Moderation do; `fill` makes the page
// exactly the viewport tall from there, 24 px clear of the bottom, so both
// panes scroll inside themselves and a pane's actions sit at its foot.
// Lock test: e2e/nav-rail-centre.spec.ts.
import Link from "next/link";
import { useT } from "@/i18n/I18nProvider";
import { Pressable } from "@/components/ui/Pressable";
import { PHONE_TOP_BAR } from "@/components/ui/FloatingBar";
import { useHideOnScroll } from "@/components/ui/useHideOnScroll";
import { createContext, useContext, type ReactNode } from "react";
import clsx from "clsx";
import { ChevronLeft } from "@/components/icons";
import { iconButtonClass } from "@/components/ui/IconButton";

const BleedContext = createContext(false);

/** Gutter the header and toolbar keep on a page whose body bleeds at md. */
export const BLEED_GUTTER = "max-lg:md:px-8";

export function AppPage({
  children,
  fill = false,
  bleed = false,
  className,
}: {
  children: ReactNode;
  /** Exactly the viewport tall from 880: split panes scroll inside. */
  fill?: boolean;
  /** Media and grids run to the rail and the screen edge from 744 to 1023, as on the phone. */
  bleed?: boolean;
  className?: string;
}) {
  return (
    <BleedContext.Provider value={bleed}>
      <div
        data-page=""
        className={clsx(
          "flex w-full flex-col",
          "min-h-[calc(100dvh-6rem)] md:min-h-dvh md:pb-12 md:pt-6 lg:px-10 lg:pt-8 xl:px-12",
          bleed ? "md:px-0" : "md:px-8",
          fill && "min-[880px]:h-dvh min-[880px]:min-h-0 min-[880px]:pb-6",
          className,
        )}
      >
        <div
          data-page-content=""
          className={clsx(
            "flex w-full flex-1 flex-col md:mx-auto md:max-w-[1200px]",
            fill && "min-[880px]:min-h-0",
          )}
        >
          {children}
        </div>
      </div>
    </BleedContext.Provider>
  );
}

export interface BackSpec {
  /** The arrow's name; "Back" when not given. */
  label?: string;
  onBack?: () => void;
  /** A link instead of a button. */
  href?: string;
  /** Where the arrow stops showing: "md" from 744, "split" from 880 (the list is beside the pane). */
  hideFrom?: "md" | "split";
}

export function PageHeader({
  title,
  actions,
  action,
  back,
  hideOnPhone = false,
  headingLevel = 1,
  flush = false,
  className,
}: {
  title: string;
  /** Right-aligned controls on the title row (md and up). */
  actions?: ReactNode;
  /** One control that stays on the phone bar's right edge too. */
  action?: ReactNode;
  /** The arrow back to the page or list they came from. */
  back?: BackSpec;
  /** The page draws its own phone header. */
  hideOnPhone?: boolean;
  /** A pane beside a list is level 2 and reads a size smaller from 880. */
  headingLevel?: 1 | 2;
  /** A pane keeps the 16 px inset of its rows from 744; flush when the page's own column sets the edge. */
  flush?: boolean;
  className?: string;
}) {
  const t = useT();
  const Heading = headingLevel === 1 ? "h1" : "h2";
  // Under 744 the header is a glass bar that slides away on scroll down and
  // returns on scroll up; from 744 it is the page's plain title row.
  const { barProps } = useHideOnScroll({ below: 744 });
  const bleed = useContext(BleedContext);
  const backClass = clsx(
    iconButtonClass("md"),
    "absolute start-3 top-2 shrink-0",
    "md:static md:-my-0.5 md:-ms-4.5 md:-me-0.5",
    back?.hideFrom === "md" && "md:hidden",
    back?.hideFrom === "split" && "min-[880px]:hidden",
  );
  const hasBack = Boolean(back && (back.href || back.onBack));
  const backLabel = back?.label ?? t("Back");
  // One header: the phone's centred title under 744, the page's left title
  // from 744, so the page carries one h1 and one back button.
  return (
    <header
      {...barProps}
      data-page-header={headingLevel === 1 ? "" : undefined}
      data-pane-header={headingLevel === 2 ? "" : undefined}
      className={clsx(
        PHONE_TOP_BAR,
        "flex h-top-bar shrink-0 items-center justify-center px-page",
        "md:h-auto md:min-h-10 md:justify-start md:gap-3",
        bleed
          ? ["md:py-0", BLEED_GUTTER, "lg:px-0"]
          : headingLevel === 2 && !flush
            ? "md:py-0"
            : "md:p-0",
        hideOnPhone && "max-md:hidden",
        className,
      )}
    >
      {back?.href ? (
        <Link href={back.href} aria-label={backLabel} className={backClass}>
          <ChevronLeft size={24} aria-hidden />
        </Link>
      ) : hasBack ? (
        <Pressable
          type="button"
          onClick={back?.onBack}
          aria-label={backLabel}
          className={backClass}
        >
          <ChevronLeft size={24} aria-hidden />
        </Pressable>
      ) : null}
      <Heading
        className={clsx(
          "truncate text-body-lg font-semibold text-text md:min-w-0 md:flex-1 md:font-display md:text-title-lg",
          headingLevel === 2 && "min-[880px]:text-title",
        )}
      >
        {title}
      </Heading>
      {actions ? (
        <div className="hidden shrink-0 items-center gap-2 md:flex">
          {actions}
        </div>
      ) : null}
      {action ? (
        <div className="absolute end-3 top-2 flex items-center md:static md:shrink-0">
          {action}
        </div>
      ) : null}
    </header>
  );
}

/** The tab or filter row under the title, aligned with the content edge. */
export function PageToolbar({
  children,
  label,
  className,
}: {
  children: ReactNode;
  label?: string;
  className?: string;
}) {
  const bleed = useContext(BleedContext);
  return (
    <div
      role={label ? "group" : undefined}
      aria-label={label}
      data-page-toolbar=""
      className={clsx(
        "flex shrink-0 flex-col md:mt-4 md:flex-row md:flex-wrap md:items-center md:gap-x-6 md:gap-y-3",
        bleed && BLEED_GUTTER,
        className,
      )}
    >
      {children}
    </div>
  );
}

/** The content area: everything under the header and toolbar. */
export function PageBody({
  children,
  className,
}: {
  children: ReactNode;
  className?: string;
}) {
  return (
    <div
      data-page-body=""
      className={clsx("flex min-h-0 flex-1 flex-col md:mt-6", className)}
    >
      {children}
    </div>
  );
}

/**
 * The state area: fills the space left and centres its one child (an
 * EmptyState, ErrorState, no-access block or spinner) on both axes.
 */
export function PageState({
  children,
  className,
}: {
  children: ReactNode;
  className?: string;
}) {
  return (
    <div
      data-page-state=""
      className={clsx(
        "flex min-h-0 flex-1 flex-col items-center justify-center py-8 md:mt-6 md:py-0",
        className,
      )}
    >
      {children}
    </div>
  );
}
