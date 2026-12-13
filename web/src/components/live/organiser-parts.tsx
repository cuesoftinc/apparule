"use client";

// Parts the organiser pages share (R23): a pill link, an event's status badge,
// and the 3:4 event card with its action pills and its skeleton (R34, R35).
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import Image from "next/image";
import Link from "next/link";
import type { ReactNode } from "react";
import { SkeletonBlock } from "@/components/ui/Skeleton";
import { TILE_ASPECT } from "@/components/ui/tile-shape";
import type { EventItem } from "@/models/entities/live";
import { eventRowLine } from "./live-format";
import { DateBlock } from "./live-parts";
import { N_ } from "@/i18n/marker";

const PILL =
  "inline-flex h-8 cursor-pointer items-center justify-center whitespace-nowrap rounded-pill border px-3.5 text-caption font-semibold transition-[color,background-color,border-color,transform] duration-120 ease-standard active:scale-[0.98] motion-reduce:transition-none motion-reduce:active:scale-100 disabled:cursor-not-allowed disabled:opacity-40";
const PILL_QUIET =
  "border-border bg-bg text-text hover:bg-hover active:bg-pressed";
const PILL_ACCENT =
  "border-transparent bg-accent text-on-accent hover:bg-accent-pressed active:bg-accent-pressed";

export function PillLink({
  href,
  children,
  tone = "quiet",
  className,
}: {
  href: string;
  children: ReactNode;
  tone?: "quiet" | "accent";
  className?: string;
}) {
  return (
    <Link
      href={href}
      className={clsx(
        PILL,
        tone === "accent" ? PILL_ACCENT : PILL_QUIET,
        className,
      )}
    >
      {children}
    </Link>
  );
}

export function PillButton({
  onClick,
  children,
  tone = "quiet",
  disabled,
  className,
  ...rest
}: {
  onClick?: () => void;
  children: ReactNode;
  tone?: "quiet" | "accent";
  disabled?: boolean;
  className?: string;
  "aria-label"?: string;
}) {
  return (
    <Pressable
      type="button"
      onClick={onClick}
      disabled={disabled}
      className={clsx(
        PILL,
        tone === "accent" ? PILL_ACCENT : PILL_QUIET,
        className,
      )}
      {...rest}
    >
      {children}
    </Pressable>
  );
}

export type EventBadge = "Draft" | "Published" | "Cancelled" | "Ended";

/** The one word a host's event wears on its card. */
export function eventBadge(event: EventItem, now = Date.now()): EventBadge {
  if (event.status === "draft") return N_("Draft");
  if (event.status === "cancelled") return N_("Cancelled");
  return Date.parse(event.ends_at) < now ? N_("Ended") : N_("Published");
}

export function StatusBadge({ label }: { label: EventBadge }) {
  return (
    <span
      data-badge={label}
      className="inline-flex h-6 items-center rounded-pill bg-media-pill px-2.5 text-micro font-semibold text-on-media"
    >
      {label}
    </span>
  );
}

/** The cover tile of an event: 3:4 at every width, date and badge over the still, title under. */
export function EventTile({
  event,
  line,
  href,
  badge,
}: {
  event: Pick<EventItem, "title" | "starts_at" | "timezone" | "cover_url">;
  line: string;
  href: string;
  badge?: EventBadge;
}) {
  return (
    <Link
      href={href}
      aria-label={`${event.title}, ${line}`}
      className={clsx(
        TILE_ASPECT,
        "group relative isolate block w-full min-w-0 cursor-pointer overflow-hidden rounded-2xl bg-immersive-card transition-transform duration-120 ease-standard active:scale-[0.99] motion-reduce:transition-none motion-reduce:active:scale-100",
      )}
    >
      {event.cover_url ? (
        <Image
          src={event.cover_url}
          alt=""
          fill
          sizes="(max-width: 743px) 50vw, 300px"
          className="object-cover transition-transform duration-200 ease-standard group-hover:scale-[1.02] motion-reduce:transition-none motion-reduce:group-hover:scale-100"
        />
      ) : null}
      <div
        aria-hidden
        className="absolute inset-x-0 bottom-0 h-32 bg-gradient-to-t from-immersive-card via-immersive-card/70 to-transparent"
      />
      <DateBlock
        iso={event.starts_at}
        timeZone={event.timezone}
        tone="card"
        className="absolute start-2.5 top-2.5"
      />
      {badge ? (
        <span className="absolute end-2.5 top-2.5">
          <StatusBadge label={badge} />
        </span>
      ) : null}
      <div className="absolute inset-x-2.5 bottom-2.5 flex min-w-0 flex-col text-on-media">
        <span className="truncate font-display text-body font-bold">
          {event.title}
        </span>
        <span className="truncate text-caption text-on-media-soft">{line}</span>
      </div>
    </Link>
  );
}

/** A host's event: the tile, then one row of up to two pills. */
export function EventCardWithActions({
  event,
  actions,
  badge,
}: {
  event: EventItem;
  actions: ReactNode;
  badge?: EventBadge;
}) {
  return (
    <article data-testid="my-event" data-badge={badge} className="min-w-0">
      <EventTile
        event={event}
        line={eventRowLine(event)}
        href={`/dashboard/events/${event.id}`}
        badge={badge}
      />
      <div className="mt-2 flex h-8 items-center gap-2 px-0.5">{actions}</div>
    </article>
  );
}

/** One event card while it loads: the tile's own shape and the action row. */
export function EventCardWithActionsSkeleton() {
  return (
    <div aria-hidden data-testid="my-event-skeleton" className="min-w-0">
      <SkeletonBlock className={clsx(TILE_ASPECT, "w-full rounded-2xl")} />
      <div className="mt-2 flex h-8 items-center gap-2 px-0.5">
        <SkeletonBlock className="h-8 w-16 rounded-pill" />
        <SkeletonBlock className="h-8 w-20 rounded-pill" />
      </div>
    </div>
  );
}
