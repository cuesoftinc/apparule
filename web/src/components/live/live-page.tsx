"use client";

// Page pieces the Runways, Events and Fashion Weeks pages add beside the
// desktop scaffold (components/dashboard/page-scaffold.tsx), which they use
// unchanged: the phone's own header (the screens keep their phone layout
// under 744), an item's title row on its own route under 880, a page that is
// only a state (a live that has not started, has ended or failed), and the
// list column of a split page.
import { ChevronLeft } from "lucide-react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import type { ReactNode } from "react";
import clsx from "clsx";
import { AdsHeader } from "@/components/ads/AdsHeader";
import {
  AppPage,
  PageHeader,
  PageState,
} from "@/components/dashboard/page-scaffold";

interface Back {
  label: string;
  href: string;
}

/**
 * The page's title row: the phone's own centred header (back arrow 16 px in,
 * an action on the right) under 744, the scaffold's left-aligned title with
 * the drill-in arrow and the actions from 744.
 */
export function LivePageHeader({
  title,
  back,
  action,
}: {
  title: string;
  back: Back;
  action?: ReactNode;
}) {
  const router = useRouter();
  return (
    <>
      <AdsHeader
        title={title}
        backHref={back.href}
        backLabel={back.label}
        action={action}
        className="px-4 md:hidden"
      />
      <PageHeader
        title={title}
        hideOnPhone
        back={{ label: back.label, onBack: () => router.push(back.href) }}
        actions={action ? <GhostEdge>{action}</GhostEdge> : undefined}
      />
    </>
  );
}

/** A ghost link at a row's right end: its label ends on the content edge. */
export function GhostEdge({ children }: { children: ReactNode }) {
  return <span className="-mr-2 flex">{children}</span>;
}

/**
 * The list column of a split page: the whole width under 880, then 320 /
 * 360 / 400 (880 to 1023 / lg / xl) beside the open pane, scrolling inside.
 * The scroll column reaches 4 px past both edges so the cards' and rows'
 * hover fill is not cut, while their pictures and text sit on the edges.
 */
export const SPLIT_LIST =
  "min-[880px]:-mx-1 min-[880px]:w-[328px] min-[880px]:shrink-0 min-[880px]:overflow-y-auto min-[880px]:px-1 lg:w-[368px] xl:w-[408px]";

/**
 * Under 744 a live page that is one state keeps the phone column it had
 * before the desktop pass (a screen-tall column, 40 px of foot, the state
 * centred in what is left under the header, with no padding of its own), so
 * the phone's empty and error blocks sit where the phone design draws them.
 * From 744 these add nothing: the scaffold's AppPage and PageState rule.
 */
export const LIVE_PHONE_COLUMN = "max-md:min-h-screen max-md:pb-10";

/** The scaffold's PageState, on the phone column above under 744. */
export function LiveState({ children }: { children: ReactNode }) {
  return <PageState className="max-md:py-0">{children}</PageState>;
}

/**
 * A page that is one state: the title row with the arrow back, then the
 * state centred in the space left, on every width.
 */
export function StatePage({
  title,
  back,
  testId,
  state,
  children,
}: {
  title: string;
  back: Back;
  testId: string;
  state: string;
  children: ReactNode;
}) {
  return (
    <AppPage className={LIVE_PHONE_COLUMN}>
      <div
        data-testid={testId}
        data-state={state}
        className="flex flex-1 flex-col"
      >
        <LivePageHeader title={title} back={back} />
        <LiveState>{children}</LiveState>
      </div>
    </AppPage>
  );
}

/**
 * An item's own title row on its route under 880 (the event, the week),
 * where it is the page's one h1: the phone's centred header under 744 (or,
 * with `phone="hidden"`, a heading for screen readers only, when the phone
 * design draws its back arrow on the picture), the scaffold's left-aligned
 * title with the arrow back from 744 to 879. From 880 the page header
 * (the list's title) takes over.
 */
export function ItemTitleRow({
  title,
  back,
  phone = "row",
}: {
  title: string;
  back: Back;
  phone?: "row" | "hidden";
}) {
  return (
    <header
      data-page-header=""
      data-item-title=""
      className={clsx(
        "shrink-0 md:mb-6 md:flex md:min-h-10 md:items-center md:gap-3 min-[880px]:hidden",
        phone === "row"
          ? "grid h-[76px] grid-cols-[1fr_auto_1fr] items-center pt-4 md:h-auto md:pt-0"
          : "max-md:sr-only",
      )}
    >
      <Link
        href={back.href}
        aria-label={back.label}
        className={clsx(
          "grid size-10 shrink-0 cursor-pointer place-items-center rounded-pill text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none md:-ml-4",
          phone === "hidden" && "max-md:hidden",
        )}
      >
        <ChevronLeft size={24} aria-hidden />
      </Link>
      <h1 className="text-body-lg font-bold text-text md:min-w-0 md:flex-1 md:truncate md:font-display md:text-title-lg md:font-semibold">
        {title}
      </h1>
      {phone === "row" ? <span className="md:hidden" /> : null}
    </header>
  );
}
