"use client";

// A creator form page (Go Live, New Event) on the desktop page scaffold:
// under 744 the phone header (back, centred title) stands; from 744 the
// title sits left. A page opened from a list carries the list as its
// `drillIn` and keeps the back arrow from 744 (New Event, from the Events
// page's Host); a page the Create menu opens is a takeover with no rail
// from 744 (the iPad app's rule), so the arrow there is a Close that goes
// back to where it came from (Go Live). The form lays out with CREATOR_FORM_GRID: the picture
// (camera preview, cover) beside the fields from 900, the fields at a
// readable width.
import clsx from "clsx";
import { ChevronLeft } from "lucide-react";
import { useRouter } from "next/navigation";
import type { ReactNode } from "react";
import { AdsHeader } from "@/components/ads/AdsHeader";
import { AppPage, PageHeader } from "@/components/dashboard/page-scaffold";
import { SkeletonBlock } from "@/components/ui/Skeleton";

/** The picture takes the room left; the fields stay readable. */
export const CREATOR_FORM_GRID =
  "grid items-start gap-x-8 min-[900px]:grid-cols-[minmax(0,1fr)_minmax(0,440px)] xl:grid-cols-[minmax(0,1fr)_minmax(0,520px)] xl:gap-x-12";

/** The row of the fields column a toggle sits on: icon on the field edge. */
export const CREATOR_TOGGLE_ROW = "flex items-center gap-3 py-3";

/** The phone header of a destination: the arrow goes back in history. */
function PhoneBackHeader({ title }: { title: string }) {
  const router = useRouter();
  return (
    <header className="grid h-[76px] grid-cols-[1fr_auto_1fr] items-center px-4 pt-4 md:hidden">
      <button
        type="button"
        aria-label="Back"
        onClick={() => {
          if (window.history.length > 1) router.back();
          else router.push("/dashboard");
        }}
        className="grid size-10 cursor-pointer place-items-center rounded-pill text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed focus-visible:ring-2 focus-visible:ring-accent motion-reduce:transition-none"
      >
        <ChevronLeft size={24} aria-hidden />
      </button>
      <h1 className="text-body-lg font-bold text-text">{title}</h1>
      <div />
    </header>
  );
}

export function CreatorPage({
  testId,
  state,
  title,
  drillIn,
  children,
}: {
  testId: string;
  state: string;
  title: string;
  /** The list this page was opened from; absent for a Create destination. */
  drillIn?: { href: string; label: string };
  children: ReactNode;
}) {
  const router = useRouter();
  return (
    <div
      data-testid={testId}
      data-state={state}
      className="flex w-full flex-col"
    >
      <AppPage className="max-md:min-h-screen">
        {drillIn ? (
          <AdsHeader
            title={title}
            backHref={drillIn.href}
            backLabel={drillIn.label}
            className="px-4 md:hidden"
          />
        ) : (
          <PhoneBackHeader title={title} />
        )}
        <PageHeader
          title={title}
          hideOnPhone
          back={
            drillIn
              ? {
                  label: drillIn.label,
                  onBack: () => router.push(drillIn.href),
                }
              : // no rail on a Create takeover: a close control leads out
                { label: "Close", onBack: () => router.back() }
          }
        />
        {children}
      </AppPage>
    </div>
  );
}

// Skeleton rows of a creator form, each the size of the row it stands for,
// so a saving form keeps its shape: a field is its 18 px label over its
// 48 px line, a toggle row its icon, label and switch.

/** A line field (LineInput, DialogField at valueSize md) while it loads. */
export function SkeletonField({
  className,
  row,
}: {
  className?: string;
  row: string;
}) {
  return (
    <div
      aria-hidden
      data-form-row={row}
      className={clsx("flex flex-col", className)}
    >
      <span className="flex h-[18px] items-center">
        <SkeletonBlock className="h-2.5 w-16 rounded-pill" />
      </span>
      <span className="flex h-12 items-center border-b border-border">
        <SkeletonBlock className="h-3.5 w-2/5 rounded-card" />
      </span>
    </div>
  );
}

/** A toggle row (icon, label, switch) while it loads. */
export function SkeletonToggle({
  className,
  row,
}: {
  className?: string;
  row: string;
}) {
  return (
    <div
      aria-hidden
      data-form-row={row}
      className={clsx(CREATOR_TOGGLE_ROW, className)}
    >
      <SkeletonBlock className="size-[22px] shrink-0 rounded-card" />
      <span className="flex flex-1 items-center">
        <SkeletonBlock className="h-3.5 w-28 rounded-card" />
      </span>
      <SkeletonBlock className="h-6 w-11 shrink-0 rounded-pill" />
    </div>
  );
}
