"use client";

// The list pane of the staff queue (Figma Web 12): the Open and Actioned
// tabs and one row per reported subject.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { ChevronRight, User } from "lucide-react";
import Link from "next/link";
import type { Report } from "@/models";
import { Bone } from "@/components/ui/Skeleton";
import { rowMeta, rowTitle } from "./labels";
import { SELECTED_ROW } from "@/components/ui/selected-row";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { tNow } from "@/i18n/marker";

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
  const t = useT();
  const items: { key: QueueTab; label: string }[] = [
    {
      key: "open",
      label: tNow("Open · {openCount}", { openCount: openCount }),
    },
    { key: "actioned", label: N_("Actioned") },
  ];
  return (
    <div
      role="tablist"
      aria-label={t("Reports")}
      className="flex gap-6 px-4 pt-3 md:-ms-2.5 md:px-0 md:pt-0"
    >
      {items.map((item) => {
        const active = tab === item.key;
        return (
          <Pressable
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
                className="absolute bottom-0 start-1/2 h-0.5 w-6 -translate-x-1/2 rtl:translate-x-1/2 rounded-pill bg-accent-start"
              />
            ) : null}
          </Pressable>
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
                // under 880 the list is alone: the phone's tint, as it was (C87)
                selected &&
                  "max-[879px]:bg-accent-start/12 max-[879px]:hover:bg-accent-start/16",
              )}
            >
              <User
                size={24}
                strokeWidth={1.5}
                aria-hidden
                className="shrink-0 text-text"
              />
              <span className="flex min-w-0 flex-1 flex-col gap-1">
                <span className="text-body text-text">{rowTitle(report)}</span>
                <span className="truncate text-micro text-text-2">
                  {rowMeta(report)}
                </span>
              </span>
              <ChevronRight
                size={20}
                aria-hidden
                className="shrink-0 text-text-2"
              />
            </Link>
          </li>
        );
      })}
    </ul>
  );
}

/** A text line's box at its line height, holding a bone of the given width. */
function LineBone({ line, bone }: { line: string; bone: string }) {
  return (
    <span className={clsx("flex items-center", line)}>
      <Bone className={clsx("h-3 rounded-pill", bone)} />
    </span>
  );
}

/**
 * The Open and Actioned tabs while the queue loads (from 744, where the
 * toolbar shows them), at the loaded tabs' places.
 */
export function QueueTabsSkeleton() {
  return (
    <div
      aria-hidden
      data-testid="queue-tabs-skeleton"
      className="flex gap-6 md:-ms-2.5"
    >
      {["w-[52px]", "w-[62px]"].map((w) => (
        <span key={w} className="flex h-9 items-center px-2.5">
          <Bone className={clsx("h-3.5 rounded-pill", w)} />
        </span>
      ))}
    </div>
  );
}

/**
 * Queue loading. Under 744 the phone's rows; from 744 the loaded rows as
 * QueueRows draws them: the 24 px glyph, the title and meta lines and the
 * chevron, 56 px tall and 4 px apart, on the list's own edges.
 */
export function QueueSkeleton() {
  const t = useT();
  return (
    <div role="status" aria-busy="true" aria-label={t("Loading")}>
      <div className="flex flex-col gap-5 px-4 pt-5 md:hidden">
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
      <div
        data-testid="queue-skeleton-wide"
        className="hidden flex-col gap-1 md:flex"
      >
        {Array.from({ length: 6 }, (_, i) => (
          <div key={i} className="flex min-h-14 items-center gap-3.5 px-4 py-2">
            <Bone className="size-6 shrink-0 rounded-md" />
            <div className="flex min-w-0 flex-1 flex-col gap-1">
              <LineBone line="h-5" bone="w-40 max-w-full" />
              <LineBone line="h-4" bone="w-24" />
            </div>
            <Bone className="size-5 shrink-0 rounded-md" />
          </div>
        ))}
      </div>
    </div>
  );
}
