"use client";

// The list pane of the staff queue (Figma Web 12): the Open and Actioned
// tabs and one row per reported subject.
import clsx from "clsx";
import { ChevronRight, User } from "lucide-react";
import Link from "next/link";
import type { Report } from "@/models";
import { Bone } from "../settings/PaneParts";
import { rowMeta, rowTitle } from "./labels";
import { SELECTED_ROW } from "@/components/ui/selected-row";

export type QueueTab = "open" | "actioned";

export const MODERATION_HOME = "/dashboard/admin/moderation";

export function QueueTabs({
  tab,
  openCount,
  onChange,
}: {
  tab: QueueTab;
  openCount: number;
  onChange: (tab: QueueTab) => void;
}) {
  const items: { key: QueueTab; label: string }[] = [
    { key: "open", label: `Open · ${openCount}` },
    { key: "actioned", label: "Actioned" },
  ];
  return (
    <div
      role="tablist"
      aria-label="Reports"
      className="flex gap-6 px-4 pt-3 md:-ml-2.5 md:px-0 md:pt-0"
    >
      {items.map((item) => {
        const active = tab === item.key;
        return (
          <button
            key={item.key}
            type="button"
            role="tab"
            aria-selected={active}
            onClick={() => onChange(item.key)}
            className={clsx(
              "relative h-9 cursor-pointer rounded-card px-2.5 text-body font-semibold",
              "transition-colors duration-120 ease-standard hover:bg-text/5 active:bg-text/10 motion-reduce:transition-none",
              active ? "text-text" : "text-text-2",
            )}
          >
            {item.label}
            {active ? (
              <span
                aria-hidden
                data-testid="tab-indicator"
                className="absolute bottom-0 left-1/2 h-0.5 w-6 -translate-x-1/2 rounded-pill bg-accent-start"
              />
            ) : null}
          </button>
        );
      })}
    </div>
  );
}

export function QueueRows({
  reports,
  selectedId,
}: {
  reports: Report[];
  selectedId: string | null;
}) {
  return (
    <ul
      data-testid="moderation-queue"
      className="flex flex-col gap-1 px-4 pt-5 md:px-0 md:pt-0"
    >
      {reports.map((report) => {
        const selected = report.id === selectedId;
        return (
          <li key={report.id}>
            <Link
              href={`${MODERATION_HOME}?report=${report.id}`}
              scroll={false}
              aria-current={selected ? "true" : undefined}
              data-testid="queue-row"
              className={clsx(
                "flex min-h-14 w-full items-center gap-3.5 rounded-card px-4 py-2 min-[880px]:rounded-2xl",
                "transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none",
                selected && SELECTED_ROW,
              )}
            >
              <User
                size={24}
                strokeWidth={1.5}
                aria-hidden
                className="shrink-0 text-text"
              />
              <span className="flex min-w-0 flex-1 flex-col gap-[3px]">
                <span className="text-body text-text">{rowTitle(report)}</span>
                <span className="truncate text-micro text-text-2">
                  {rowMeta(report)}
                </span>
              </span>
              <ChevronRight
                size={20}
                aria-hidden
                className="shrink-0 text-text-2 rtl:rotate-180"
              />
            </Link>
          </li>
        );
      })}
    </ul>
  );
}

export function QueueSkeleton() {
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label="Loading"
      className="flex flex-col gap-5 px-4 pt-5 md:pt-2"
    >
      {Array.from({ length: 6 }, (_, i) => (
        <div key={i} className="flex items-center gap-3">
          <Bone className="size-11 shrink-0 rounded-pill" />
          <div className="flex min-w-0 flex-1 flex-col gap-2">
            <Bone className="h-3 w-full rounded-pill" />
            <Bone className="h-3 w-[100px] rounded-pill" />
          </div>
        </div>
      ))}
    </div>
  );
}
