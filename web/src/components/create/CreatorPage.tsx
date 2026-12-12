"use client";

// A creator form page (Go Live, New Event) on the desktop page scaffold:
// under 744 the phone header (back, centred title) stands; from 744 the
// title sits left. A page opened from a list carries the list as its
// `drillIn` and keeps the back arrow from 744 (New Event, from the Events
// page's Host); a page the Create menu opens is a destination, so from 744
// it has no back arrow and the phone's arrow goes back to where it came
// from (Go Live). The form lays out with CREATOR_FORM_GRID: the picture
// (camera preview, cover) beside the fields from 900, the fields at a
// readable width.
import { IconButton } from "@/components/ui/IconButton";
import clsx from "clsx";
import { ChevronLeft } from "@/components/icons";
import { useRouter } from "next/navigation";
import type { ReactNode } from "react";
import { AdsHeader } from "@/components/ads/AdsHeader";
import { AppPage, PageHeader } from "@/components/dashboard/page-scaffold";
import { SkeletonBlock } from "@/components/ui/Skeleton";
import { useT } from "@/i18n/I18nProvider";

/** The picture takes the room left; the fields stay readable. */
export const CREATOR_FORM_GRID =
  "grid items-start gap-x-8 min-[900px]:grid-cols-[minmax(0,1fr)_minmax(0,440px)] xl:grid-cols-[minmax(0,1fr)_minmax(0,520px)] xl:gap-x-12";

/** A cover or camera preview beside its fields (New Event, Go Live): one full-width column on a phone, then both columns centred at fixed widths from 744, so no void opens between them. */
export const CREATOR_PICTURE_FORM_GRID =
  "mx-auto grid w-full max-w-[480px] items-start gap-x-6 md:max-w-[640px] md:grid-cols-[minmax(0,230px)_minmax(0,1fr)] min-[900px]:max-w-none min-[900px]:grid-cols-[minmax(0,340px)_minmax(0,440px)] min-[900px]:justify-center min-[900px]:gap-x-8 xl:grid-cols-[minmax(0,380px)_minmax(0,480px)] xl:gap-x-12";

/** The row of the fields column a toggle sits on: icon on the field edge. */
export const CREATOR_TOGGLE_ROW = "flex items-center gap-3 py-3";

/** The phone header of a destination: the arrow goes back in history. */
function PhoneBackHeader({ title }: { title: string }) {
  const t = useT();
  const router = useRouter();
  return (
    <header className="grid h-[76px] grid-cols-[1fr_auto_1fr] items-center px-4 pt-4 md:hidden">
      <IconButton
        size="md"
        type="button"
        aria-label={t("Back")}
        onClick={() => {
          if (window.history.length > 1) router.back();
          else router.push("/dashboard");
        }}
        className="focus-visible:ring-2 focus-visible:ring-accent"
      >
        <ChevronLeft size={24} aria-hidden />
      </IconButton>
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
              : undefined
          }
        />
        {children}
      </AppPage>
    </div>
  );
}

// Skeleton rows of a creator form, each the size of the row it stands for,
// so a saving form keeps its shape: a field is its 20 px label over its
// 44 px boxed field, a toggle row its icon, label and switch.

/** A boxed field (TextField, DialogField) while it loads. */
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
      className={clsx("flex flex-col gap-2", className)}
    >
      <span className="flex h-5 items-center">
        <SkeletonBlock className="h-2.5 w-16 rounded-pill" />
      </span>
      <span className="flex h-11 items-center rounded-card border border-border px-3">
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
