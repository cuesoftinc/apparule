"use client";

// A creator form page (Go Live, New Event) on the desktop page scaffold:
// under 744 the phone header (back, centred title) stands; from 744 the
// title sits left with the back arrow, since these pages are opened from a
// list (runways, events), not from the rail. The form lays out with
// CREATOR_FORM_GRID: the picture (camera preview, cover) beside the fields
// from 900, the fields at a readable width.
import { useRouter } from "next/navigation";
import type { ReactNode } from "react";
import { AdsHeader } from "@/components/ads/AdsHeader";
import { AppPage, PageHeader } from "@/components/dashboard/page-scaffold";

/** The picture takes the room left; the fields stay readable. */
export const CREATOR_FORM_GRID =
  "grid gap-x-8 min-[900px]:grid-cols-[minmax(0,1fr)_minmax(0,440px)] xl:grid-cols-[minmax(0,1fr)_minmax(0,520px)] xl:gap-x-12";

export function CreatorPage({
  testId,
  state,
  title,
  backHref,
  backLabel,
  children,
}: {
  testId: string;
  state: string;
  title: string;
  backHref: string;
  backLabel: string;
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
        <AdsHeader
          title={title}
          backHref={backHref}
          backLabel={backLabel}
          className="px-4 md:hidden"
        />
        <PageHeader
          title={title}
          hideOnPhone
          back={{ label: backLabel, onBack: () => router.push(backHref) }}
        />
        {children}
      </AppPage>
    </div>
  );
}
