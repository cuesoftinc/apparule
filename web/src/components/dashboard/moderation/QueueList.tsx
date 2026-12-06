"use client";

// The list pane of the staff queue (Figma Web 12): Moderation, its one-line
// subtitle, the Open and Actioned tabs and one row per reported subject.
import clsx from "clsx";
import { ChevronLeft, ChevronRight, User } from "lucide-react";
import Link from "next/link";
import type { ReactNode } from "react";
import type { Report } from "@/models";
import { Bone } from "../settings/PaneParts";
import { rowMeta, rowTitle } from "./labels";

export type QueueTab = "open" | "actioned";

export const MODERATION_HOME = "/dashboard/admin/moderation";

export function QueueHeader({
  backHref,
  children,
}: {
  backHref: string;
  children?: ReactNode;
}) {
  return (
    <header className="flex flex-col">
      {/* Phone: back arrow and a centred title; wide: the big title. */}
      <div className="relative flex h-[67px] items-end justify-center pb-2.5 min-[880px]:hidden">
        <Link
          href={backHref}
          aria-label="Back"
          className="absolute left-3 top-[26px] grid size-10 cursor-pointer place-items-center rounded-pill text-text transition-colors duration-120 ease-standard hover:bg-text/5 active:bg-text/10 motion-reduce:transition-none"
        >
          <ChevronLeft size={24} aria-hidden />
        </Link>
        <h1 className="text-body-lg font-semibold text-text">Moderation</h1>
      </div>
      <div className="hidden px-4 pt-[33px] min-[880px]:block">
        <h1 className="font-display text-title-lg font-bold text-text">
          Moderation
        </h1>
        <p className="pt-1 text-body text-text-2">
          Open reports first, then the audit trail.
        </p>
      </div>
      {children}
    </header>
  );
}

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
    <div role="tablist" aria-label="Reports" className="flex gap-6 px-4 pt-3">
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
      className="flex flex-col gap-1 px-4 pt-5"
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
                "flex min-h-14 w-full items-center gap-3.5 rounded-card px-4 py-2",
                "transition-colors duration-120 ease-standard motion-reduce:transition-none",
                selected
                  ? "min-[880px]:bg-accent-start/12 min-[880px]:hover:bg-accent-start/16"
                  : "hover:bg-text/5 active:bg-text/10",
              )}
            >
              <User
                size={24}
                strokeWidth={1.5}
                aria-hidden
                className="shrink-0 text-text"
              />
              <span className="flex min-w-0 flex-1 flex-col gap-[3px]">
                <span className="truncate text-body text-text">
                  {rowTitle(report)}
                </span>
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
      className="flex flex-col gap-5 px-4 pt-5"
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
