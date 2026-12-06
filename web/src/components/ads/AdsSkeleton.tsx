"use client";

// Loading skeletons of the console: bones in the loaded layout.
import clsx from "clsx";

const BONE =
  "animate-pulse rounded-card bg-border motion-reduce:animate-none";

export function Bone({ className }: { className?: string }) {
  return <span aria-hidden className={clsx("block", BONE, className)} />;
}

export function StatTilesSkeleton() {
  return (
    <div className="grid grid-cols-3 gap-2" aria-hidden>
      {[0, 1, 2].map((i) => (
        <div key={i} className="flex flex-col gap-2 rounded-card bg-raised p-3">
          <Bone className="h-2.5 w-[46%]" />
          <Bone className="h-4 w-[60%]" />
        </div>
      ))}
    </div>
  );
}

export function CampaignRowsSkeleton() {
  return (
    <ul aria-hidden className="flex flex-col gap-4">
      {[0, 1, 2, 3].map((i) => (
        <li key={i} className="flex items-center gap-3">
          <Bone className="size-[54px] shrink-0" />
          <div className="flex flex-1 flex-col gap-2">
            <Bone className="h-2.5 w-[60%]" />
            <Bone className="h-2.5 w-[42%]" />
          </div>
        </li>
      ))}
    </ul>
  );
}

export function ManagerListSkeleton() {
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label="Loading campaigns"
      className="flex flex-col gap-4"
    >
      <StatTilesSkeleton />
      <div className="flex gap-2">
        {["w-11", "w-14", "w-[72px]", "w-[52px]"].map((w) => (
          <Bone key={w} className={`h-8 rounded-pill ${w}`} />
        ))}
      </div>
      <CampaignRowsSkeleton />
    </div>
  );
}

export function CampaignDetailSkeleton() {
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label="Loading campaign"
      className="flex flex-col gap-5 px-4"
    >
      <div className="flex items-center gap-3">
        <Bone className="size-[54px] shrink-0" />
        <div className="flex flex-1 flex-col gap-2">
          <Bone className="h-2.5 w-[40%]" />
          <Bone className="h-2.5 w-[24%]" />
        </div>
      </div>
      <div className="flex flex-col gap-2">
        <Bone className="h-2.5 w-24" />
        <Bone className="h-2.5 w-[44%]" />
      </div>
      <StatTilesSkeleton />
      <div className="flex flex-col gap-3">
        <Bone className="h-2.5 w-28" />
        <Bone className="h-28 w-full" />
      </div>
    </div>
  );
}

export function ReviewSkeleton() {
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label="Checking your ad"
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
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label="Loading"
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

export function ReceiptsSkeleton() {
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label="Loading receipts"
      className="flex flex-col gap-4"
    >
      <div className="flex gap-2" aria-hidden>
        {[0, 1, 2, 3, 4].map((i) => (
          <Bone key={i} className="h-8 w-12 rounded-pill" />
        ))}
      </div>
      <CampaignRowsSkeleton />
    </div>
  );
}
