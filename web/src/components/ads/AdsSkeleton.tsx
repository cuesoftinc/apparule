"use client";

// Loading skeletons of the console: bones in the loaded layout.
import clsx from "clsx";
import { useT } from "@/i18n/I18nProvider";

const BONE = "animate-pulse rounded-card bg-border motion-reduce:animate-none";

export function Bone({ className }: { className?: string }) {
  return <span aria-hidden className={clsx("block", BONE, className)} />;
}

/** A text line's box at its line height, holding a bone of the given width. */
export function LineBone({ line, bone }: { line: string; bone: string }) {
  return (
    <span className={clsx("flex items-center", line)}>
      <Bone className={clsx("h-2.5", bone)} />
    </span>
  );
}

/** AdStats loading: a caption over a Title/24 figure, three across. */
export function StatTilesSkeleton({ className }: { className?: string }) {
  return (
    <div className={clsx("grid grid-cols-3 gap-2 px-3", className)} aria-hidden>
      {[0, 1, 2].map((i) => (
        <div key={i} className="flex flex-col gap-0.5">
          <LineBone line="h-[18px]" bone="w-[46%]" />
          <LineBone line="h-[30px]" bone="h-5 w-[60%]" />
        </div>
      ))}
    </div>
  );
}

/** A Campaign Row: the 54 px creative, the name and the badge line. */
function RowBone({ className }: { className?: string }) {
  return (
    <div
      className={clsx(
        "flex items-center gap-3.5 py-2 ps-3 pe-2 md:-mx-3",
        className,
      )}
    >
      <Bone className="size-[54px] shrink-0" />
      <div className="flex flex-1 flex-col gap-1">
        <LineBone line="h-6" bone="h-3 w-[60%]" />
        <LineBone line="h-5" bone="w-[42%]" />
      </div>
    </div>
  );
}

export function CampaignRowsSkeleton() {
  return (
    <div aria-hidden className="flex flex-col">
      {[0, 1, 2, 3].map((i) => (
        <RowBone key={i} />
      ))}
    </div>
  );
}

/**
 * The manager's list column while it loads, in the loaded order and gaps:
 * the 30-day stats, the status chips 24 px under them, the rows 16 px under
 * the chips.
 */
export function ManagerListSkeleton() {
  const t = useT();
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label={t("Loading campaigns")}
      className="flex flex-col"
    >
      <StatTilesSkeleton className="md:px-0" />
      <div className="mt-6 flex gap-2 px-2 md:px-0">
        {["w-11", "w-14", "w-[72px]", "w-[52px]"].map((w) => (
          <Bone key={w} className={`h-8 rounded-pill ${w}`} />
        ))}
      </div>
      <div className="mt-4">
        <CampaignRowsSkeleton />
      </div>
    </div>
  );
}

/**
 * The detail pane's body and foot while it loads, each block where the
 * loaded pane draws it: the campaign row, the spend bar, the stats as plain
 * figures, Reach per Day with its chart, Details, then two actions.
 */
export function CampaignDetailSkeleton() {
  const t = useT();
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label={t("Loading campaign")}
      data-testid="campaign-detail-skeleton"
      className="flex flex-1 flex-col min-[880px]:min-h-0"
    >
      <div className="flex flex-1 flex-col gap-4 px-2 pb-4 md:mt-4 md:px-0">
        <RowBone />
        <div className="flex flex-col gap-2 px-3 md:px-0">
          <LineBone line="h-[18px]" bone="w-[36%]" />
          <Bone className="h-2 w-full rounded-pill" />
        </div>
        <StatTilesSkeleton className="md:px-0" />
        <div className="px-3 md:px-0">
          <LineBone line="h-6" bone="h-3 w-28" />
          <LineBone line="h-[18px]" bone="w-44" />
          <Bone className="mt-4 h-[158px] w-full" />
        </div>
        <div>
          <span className="block px-3 md:px-0">
            <LineBone line="h-5" bone="w-16" />
          </span>
          <div className="mt-2 flex items-center gap-3 px-3 py-1.5 md:-mx-3">
            <Bone className="size-9 shrink-0 rounded-pill" />
            <div className="flex flex-col">
              <LineBone line="h-5" bone="w-20" />
              <LineBone line="h-[18px]" bone="w-32" />
            </div>
          </div>
        </div>
      </div>
      <div className="flex shrink-0 flex-col gap-2 px-2 pb-4 pt-2 md:px-0 min-[880px]:pb-0 min-[880px]:pt-4">
        <Bone className="h-12 w-full" />
        <Bone className="h-12 w-full" />
      </div>
    </div>
  );
}

export function ReviewSkeleton() {
  const t = useT();
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label={t("Checking your ad")}
      className="flex flex-col gap-5"
    >
      <div className="flex items-center gap-3">
        <Bone className="size-[54px] shrink-0" />
        <div className="flex flex-1 flex-col gap-2">
          <Bone className="h-2.5 w-[50%]" />
          <Bone className="h-2.5 w-[30%]" />
        </div>
      </div>
      <div className="flex flex-col items-center gap-3 py-4">
        <Bone className="size-[60px] rounded-pill" />
        <Bone className="h-3 w-32" />
        <Bone className="h-2.5 w-64" />
      </div>
      {[0, 1, 2].map((i) => (
        <Bone key={i} className="h-3 w-[70%]" />
      ))}
    </div>
  );
}

export function FormSkeleton({ rows = 4 }: { rows?: number }) {
  const t = useT();
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label={t("Loading")}
      className="flex flex-col gap-6"
    >
      {Array.from({ length: rows }, (_, i) => (
        <div key={i} className="flex flex-col gap-2">
          <Bone className="h-2.5 w-24" />
          <Bone className="h-10 w-full" />
        </div>
      ))}
    </div>
  );
}

/** The receipts' currency chips while they load, in the toolbar's place. */
export function ReceiptChipsSkeleton() {
  return (
    <div className="mt-2 flex gap-2 px-3 md:mt-0 md:px-0" aria-hidden>
      {[0, 1, 2, 3, 4].map((i) => (
        <Bone key={i} className="h-8 w-12 rounded-pill" />
      ))}
    </div>
  );
}

/**
 * The receipts while they load, row for row as ReceiptRow draws them: a
 * list under 1024, the table with its heading line from 1024.
 */
export function ReceiptsSkeleton() {
  const t = useT();
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label={t("Loading receipts")}
      data-testid="receipts-skeleton"
      className="flex flex-col"
    >
      <div aria-hidden className="hidden border-b border-border pb-2 lg:block">
        <LineBone line="h-[18px]" bone="w-24" />
      </div>
      <div
        aria-hidden
        className="mt-4 flex flex-col gap-1 md:-mx-3 md:mt-0 lg:mx-0 lg:gap-0"
      >
        {[0, 1, 2, 3, 4].map((i) => (
          <div
            key={i}
            className="flex items-center gap-3 px-3 py-2 lg:border-b lg:border-border lg:px-0 lg:py-3"
          >
            <Bone className="size-10 shrink-0 rounded-pill" />
            <div className="flex min-w-0 flex-1 flex-col">
              <LineBone line="h-5" bone="w-40" />
              <span className="lg:hidden">
                <LineBone line="h-4" bone="w-56" />
              </span>
            </div>
            <LineBone line="h-5" bone="w-20" />
          </div>
        ))}
      </div>
    </div>
  );
}
