"use client";

// Loading layouts that mirror the loaded Orders panes (Figma Web 06).
import clsx from "clsx";

/** One skeleton block in the Figma skeleton grey, with the shared shimmer. */
function Bone({ className }: { className?: string }) {
  return (
    <div
      aria-hidden="true"
      className={clsx(
        "relative overflow-hidden bg-border",
        "after:absolute after:inset-0 after:-translate-x-full after:bg-gradient-to-r after:from-transparent after:via-white/8 after:to-transparent",
        "after:animate-[shimmer_1.2s_linear_infinite] motion-reduce:after:animate-none",
        className,
      )}
    />
  );
}

/** Three cards: a 64 px block and three lines each. */
export function OrdersListSkeleton() {
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label="Loading"
      className="flex flex-col"
    >
      {Array.from({ length: 3 }, (_, i) => (
        <div key={i} className="px-4 py-2 md:px-0">
          <div className="flex gap-3 p-4">
            <Bone className="size-16 shrink-0 rounded-card" />
            <div className="flex flex-1 flex-col gap-2 pt-1">
              <Bone className="h-3 w-[128px] max-w-full rounded-pill" />
              <Bone className="h-3 w-[86px] max-w-full rounded-pill" />
              <Bone className="h-3 w-[56px] max-w-full rounded-pill" />
            </div>
          </div>
        </div>
      ))}
    </div>
  );
}

/** Summary card, banner and six timeline rows. */
export { Bone };

export function OrderDetailSkeleton() {
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label="Loading"
      className="flex flex-col"
    >
      <div className="px-4 py-2 md:px-0">
        <div className="flex gap-3 p-4">
          <Bone className="size-16 shrink-0 rounded-card" />
          <div className="flex flex-1 flex-col gap-2 pt-1">
            <Bone className="h-3 w-[160px] max-w-full rounded-pill" />
            <Bone className="h-3 w-[110px] max-w-full rounded-pill" />
            <Bone className="h-3 w-[70px] max-w-full rounded-pill" />
          </div>
        </div>
      </div>
      <div className="flex items-center gap-3 px-8 py-3">
        <Bone className="size-6 shrink-0 rounded-pill" />
        <div className="flex flex-1 flex-col gap-2">
          <Bone className="h-3 w-[120px] max-w-full rounded-pill" />
          <Bone className="h-3 w-[200px] max-w-full rounded-pill" />
        </div>
      </div>
      <div className="flex flex-col gap-5 px-4 pt-6">
        {Array.from({ length: 6 }, (_, i) => (
          <div key={i} className="flex items-start gap-3">
            <Bone className="mt-1 size-3 shrink-0 rounded-pill" />
            <div className="flex flex-col gap-2">
              <Bone className="h-3 w-[90px] rounded-pill" />
              <Bone className="h-3 w-[60px] rounded-pill" />
            </div>
          </div>
        ))}
      </div>
    </div>
  );
}
