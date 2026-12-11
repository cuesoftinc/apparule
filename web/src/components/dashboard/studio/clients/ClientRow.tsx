"use client";

// One client of the book (R21): initials, name, contact, when they were last
// measured and the order count; a Shared chip when their own Apparule
// measurements are linked. The skeleton below draws the same row (R35).
import Link from "next/link";
import clsx from "clsx";
import { ChevronRight } from "@/components/icons";
import type { Client } from "@/models/entities/client-book";
import { SkeletonBlock } from "@/components/ui/Skeleton";
import {
  clientInitials,
  contactLine,
  measuredLine,
  ordersLine,
  shareBadge,
} from "./client-book-data";
import { useT } from "@/i18n/I18nProvider";

const ROW =
  "flex min-h-[72px] w-full items-center gap-3 border-b border-border px-page py-3 md:px-3";

export function ClientRow({ client }: { client: Client }) {
  const badge = shareBadge(client);
  return (
    <Link
      href={`/dashboard/studio/clients/${client.id}`}
      data-testid="client-row"
      className={clsx(
        ROW,
        "cursor-pointer text-start transition-colors duration-120 ease-standard hover:bg-text/5 active:bg-text/10 motion-reduce:transition-none",
      )}
    >
      <span
        aria-hidden
        className="grid size-11 shrink-0 place-items-center rounded-pill bg-accent-tint text-body font-semibold text-accent"
      >
        {clientInitials(client.name)}
      </span>
      <span className="flex min-w-0 flex-1 flex-col">
        <span className="truncate text-body font-semibold text-text">
          {client.name}
        </span>
        <span className="truncate text-micro text-text-2">
          {contactLine(client)}
        </span>
      </span>
      <span className="flex shrink-0 flex-col items-end gap-0.5 text-micro text-text-2">
        <span>{measuredLine(client)}</span>
        <span className="flex items-center gap-2">
          {badge ? (
            <span
              data-testid="client-share-badge"
              className="rounded-pill bg-accent-tint px-2 py-0.5 text-micro font-semibold text-accent"
            >
              {badge}
            </span>
          ) : null}
          <span>{ordersLine(client.order_count)}</span>
        </span>
      </span>
      <ChevronRight size={20} aria-hidden className="shrink-0 text-text-2" />
    </Link>
  );
}

/** The loading rows: the loaded row's circle, two lines and the right-hand pair. */
export function ClientRowsSkeleton({
  count = 7,
  next = false,
}: {
  count?: number;
  /** The rows a next page will be, under the loaded ones. */
  next?: boolean;
}) {
  const t = useT();
  return (
    <ul
      aria-busy="true"
      aria-label={t("Loading clients")}
      data-testid={next ? "clients-loading-more" : "clients-loading"}
    >
      {Array.from({ length: count }, (_, i) => (
        <li key={i} aria-hidden className={ROW}>
          <SkeletonBlock className="size-11 shrink-0 rounded-pill" />
          <span className="flex min-w-0 flex-1 flex-col gap-1.5">
            <SkeletonBlock className="h-4 w-40 max-w-full rounded-card" />
            <SkeletonBlock className="h-3 w-28 max-w-full rounded-card" />
          </span>
          <span className="flex shrink-0 flex-col items-end gap-1.5">
            <SkeletonBlock className="h-3 w-24 rounded-card" />
            <SkeletonBlock className="h-3 w-14 rounded-card" />
          </span>
          <SkeletonBlock className="size-5 shrink-0 rounded-pill" />
        </li>
      ))}
    </ul>
  );
}
