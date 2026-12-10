"use client";

// Shared pieces of the live, events and fashion week screens: the section
// head, the Live Tile, the Date Block, the Event Card and Event Row, the
// Fashion Week Card, and the page column.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import Image from "next/image";
import Link from "next/link";
import { CalendarDays, ChevronRight, Eye } from "lucide-react";
import type { ReactNode } from "react";
import { Avatar } from "@/components/ui/Avatar";
import { SkeletonBlock } from "@/components/ui/Skeleton";
import { TILE_ASPECT } from "@/components/ui/tile-shape";
import { formatCount } from "@/lib/format";
import type {
  EventItem,
  FashionWeek,
  LiveReplay,
  LiveStream,
} from "@/models/entities/live";
import {
  dateBlock,
  eventCardLine,
  eventRowLine,
  formatStamp,
  weekCounts,
  weekHasShows,
  weekLine,
} from "./live-format";
import { useT } from "@/i18n/I18nProvider";

/** The centred 648 px column of the single-purpose screens. */
export function LiveColumn({
  children,
  testId,
  state,
  className,
}: {
  children: ReactNode;
  testId: string;
  state?: string;
  className?: string;
}) {
  return (
    <div
      data-testid={testId}
      data-state={state}
      className={clsx(
        "mx-auto flex min-h-screen w-full max-w-[648px] flex-col px-4 pb-10",
        className,
      )}
    >
      {children}
    </div>
  );
}

const SECTION_HEAD =
  "mt-5 flex items-center justify-between md:mt-8 md:min-h-10";

/** A section head while it loads: the head's own box and a title bar. */
export function SectionHeadSkeleton() {
  return (
    <div aria-hidden className={SECTION_HEAD}>
      <SkeletonBlock className="h-2.5 w-[86px] rounded-pill" />
    </div>
  );
}

export function SectionHead({
  title,
  actionLabel,
  onAction,
  href,
}: {
  title: string;
  actionLabel?: string;
  onAction?: () => void;
  href?: string;
}) {
  const action = actionLabel ? (
    <span className="inline-flex items-center gap-0.5">
      {actionLabel}
      <ChevronRight size={14} aria-hidden />
    </span>
  ) : null;
  // From 744 the link's padding bleeds, so its label ends on the content edge.
  const classes =
    "cursor-pointer rounded-card px-1 py-0.5 md:-me-1 text-caption font-medium text-text-2 transition-colors duration-120 ease-standard hover:bg-hover hover:text-text active:bg-pressed motion-reduce:transition-none";
  return (
    <div className={SECTION_HEAD}>
      <h2 className="text-body font-medium text-text md:font-display md:text-title md:font-semibold">
        {title}
      </h2>
      {href && action ? (
        <Link href={href} className={classes}>
          {action}
        </Link>
      ) : onAction && action ? (
        <Pressable type="button" onClick={onAction} className={classes}>
          {action}
        </Pressable>
      ) : null}
    </div>
  );
}

const PILL =
  "inline-flex h-6 items-center gap-1 rounded-pill px-2 text-micro font-bold text-on-media";

/** The red Live badge. */
export function LiveBadge({ className }: { className?: string }) {
  const t = useT();
  return (
    <span className={clsx(PILL, "bg-live", className)}>
      <span aria-hidden className="size-1.5 rounded-pill bg-on-media" />

      {t("LIVE")}
    </span>
  );
}

/** The viewer count chip: an eye and the count. */
export function ViewerCount({
  count,
  plain = false,
  className,
}: {
  count: number;
  /** Drops the pill fill, for a count that sits straight on the picture. */
  plain?: boolean;
  className?: string;
}) {
  const t = useT();
  return (
    <span
      className={clsx(
        PILL,
        "font-semibold",
        !plain && "bg-media-pill",
        className,
      )}
      aria-label={t("{count} watching", { count: formatCount(count) })}
    >
      <Eye size={13} aria-hidden />
      {formatCount(count)}
    </span>
  );
}

type TileSource =
  | { kind: "live"; stream: LiveStream }
  | { kind: "upcoming"; stream: LiveStream }
  | { kind: "replay"; replay: LiveReplay };

/** A stream as a 3:4 tile: badge and count over the still, host and title under it. */
export function LiveTile({ source }: { source: TileSource }) {
  const t = useT();
  const host =
    source.kind === "replay" ? source.replay.designer : source.stream.host;
  const title =
    source.kind === "replay" ? source.replay.caption : source.stream.title;
  const image =
    source.kind === "replay"
      ? source.replay.playback.poster_url
      : source.stream.cover_url;
  const href =
    source.kind === "replay"
      ? `/p/${source.replay.id}`
      : `/dashboard/live/${source.stream.id}`;
  return (
    <Link
      href={href}
      data-testid="live-tile"
      data-kind={source.kind}
      aria-label={`${host.display_name}, ${title}`}
      className={clsx(
        TILE_ASPECT,
        "group relative isolate block min-w-0 cursor-pointer overflow-hidden rounded-2xl bg-immersive-card transition-transform duration-120 ease-standard active:scale-[0.99] motion-reduce:transition-none motion-reduce:active:scale-100",
      )}
    >
      {image ? (
        <Image
          src={image}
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
      <div className="absolute inset-x-2.5 top-2.5 flex items-start justify-between">
        {source.kind === "live" ? <LiveBadge /> : null}
        {source.kind === "upcoming" ? (
          <span className={clsx(PILL, "bg-media-pill font-semibold")}>
            <CalendarDays size={13} aria-hidden />
            {formatStamp(
              source.stream.scheduled_at ?? new Date().toISOString(),
            )}
          </span>
        ) : null}
        {source.kind === "replay" ? (
          <span className={clsx(PILL, "bg-media-pill font-semibold")}>
            {t("Replay")}
          </span>
        ) : null}
        {source.kind === "live" ? (
          <ViewerCount count={source.stream.viewers} />
        ) : null}
        {source.kind === "replay" ? (
          <ViewerCount count={source.replay.view_count} />
        ) : null}
      </div>
      <div className="absolute inset-x-2.5 bottom-2.5 flex items-center gap-2">
        <Avatar
          size={32}
          className="rounded-pill ring-2 ring-white/80"
          name={host.display_name}
          src={host.avatar_url}
        />
        <div className="flex min-w-0 flex-col text-on-media">
          <span className="truncate font-display text-caption font-bold">
            {host.display_name}
          </span>
          <span className="truncate text-caption text-on-media-soft">
            {title}
          </span>
        </div>
      </div>
    </Link>
  );
}

/** One stream tile while it loads: the tile's own shape. */
export function LiveTileSkeleton() {
  return <SkeletonBlock className={clsx(TILE_ASPECT, "w-full rounded-2xl")} />;
}

/** The tile grid while it loads: the same grid, a first screen of tile shapes. */
export function TileGridSkeleton({ count = 6 }: { count?: number }) {
  const t = useT();
  return (
    <div aria-hidden data-testid="tile-grid-skeleton">
      <TileGrid label={t("Loading")}>
        {Array.from({ length: count }, (_, i) => (
          <div role="listitem" key={i}>
            <LiveTileSkeleton />
          </div>
        ))}
      </TileGrid>
    </div>
  );
}

export function TileGrid({
  children,
  label,
}: {
  children: ReactNode;
  label: string;
}) {
  return (
    <div
      role="list"
      aria-label={label}
      // Phones keep two columns; from 744 the tiles stay one size and the
      // column count follows the width (2 at 744, 3 at 834 and 1024, 4 at 1280, 5 at 1440).
      className="mt-3 grid grid-cols-2 gap-3 md:mt-4 md:grid-cols-[repeat(auto-fill,minmax(212px,1fr))] md:gap-4 [&>*]:min-w-0"
    >
      {children}
    </div>
  );
}

/** Month over day. */
export function DateBlock({
  iso,
  timeZone,
  tone = "plain",
  className,
}: {
  iso: string;
  timeZone?: string;
  tone?: "plain" | "card";
  className?: string;
}) {
  const { month, day } = dateBlock(iso, timeZone);
  return (
    <span
      className={clsx(
        "flex shrink-0 flex-col items-center justify-center text-center",
        tone === "card" && "h-14 w-[52px] rounded-xl bg-bg-elev shadow-sm",
        className,
      )}
    >
      <span className="text-micro font-medium uppercase leading-4 text-text-2">
        {month}
      </span>
      <span className="font-display text-title font-medium leading-6 text-text">
        {day}
      </span>
    </span>
  );
}

/** The next event's card while it loads: the card's own cover shape, title and line, going count and the two chips. */
export function EventCardSkeleton() {
  return (
    <article
      aria-hidden
      data-testid="event-card-skeleton"
      className="flex flex-col"
    >
      <SkeletonBlock className={clsx(TILE_ASPECT, "w-full rounded-2xl")} />
      <div className="-mb-1 mt-2 px-1 py-1">
        <span className="flex h-[22px] items-center">
          <SkeletonBlock className="h-3 w-[180px] rounded-pill" />
        </span>
        <span className="mt-0.5 flex h-[18px] items-center">
          <SkeletonBlock className="h-2.5 w-[140px] rounded-pill" />
        </span>
      </div>
      <div className="mt-3 flex items-center justify-between gap-2 px-1">
        <span className="flex h-[18px] items-center">
          <SkeletonBlock className="h-2.5 w-[72px] rounded-pill" />
        </span>
        <span className="flex gap-2">
          <SkeletonBlock className="h-8 w-[94px] rounded-pill" />
          <SkeletonBlock className="h-8 w-[70px] rounded-pill" />
        </span>
      </div>
    </article>
  );
}

/** The next event as a card: cover with its Date Block, title, line, going count and the RSVP chips. */
export function EventCard({
  event,
  href,
  selected,
  actions,
}: {
  event: EventItem;
  href: string;
  selected?: boolean;
  actions?: ReactNode;
}) {
  const t = useT();
  return (
    <article
      data-testid="event-card"
      aria-current={selected ? "true" : undefined}
      className="flex flex-col"
    >
      <Link
        href={href}
        className={clsx(
          TILE_ASPECT,
          "group relative block w-full cursor-pointer overflow-hidden rounded-2xl bg-raised transition-opacity duration-120 ease-standard active:opacity-90 motion-reduce:transition-none",
        )}
        aria-label={`${event.title}, ${eventCardLine(event)}`}
      >
        {event.cover_url ? (
          <Image
            src={event.cover_url}
            alt=""
            fill
            sizes="(max-width: 743px) 100vw, 380px"
            className="object-cover transition-transform duration-200 ease-standard group-hover:scale-[1.02] motion-reduce:transition-none motion-reduce:group-hover:scale-100"
          />
        ) : null}
        <DateBlock
          iso={event.starts_at}
          timeZone={event.timezone}
          tone="card"
          className="absolute start-3 top-3"
        />
      </Link>
      <Link
        href={href}
        className="-mb-1 mt-2 block cursor-pointer rounded-card px-1 py-1 transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
      >
        <h3 className="font-display text-body-lg font-medium text-text">
          {event.title}
        </h3>
        <p className="mt-0.5 truncate text-caption text-text-2">
          {eventCardLine(event)}
        </p>
      </Link>
      <div className="mt-3 flex items-center justify-between gap-2 px-1">
        <span className="tnum text-caption text-text-2">
          {formatCount(event.going_count)} {t("going")}
        </span>
        {actions}
      </div>
    </article>
  );
}

/** An event as a row: Date Block, title and lines, a small cover. */
export function EventRow({
  event,
  href,
  selected,
}: {
  event: EventItem;
  href: string;
  selected?: boolean;
}) {
  const t = useT();
  return (
    <Link
      href={href}
      data-testid="event-row"
      aria-current={selected ? "true" : undefined}
      className={clsx(
        "flex cursor-pointer items-center gap-3 rounded-card px-1 py-2 md:-mx-1 transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none",
        selected && "bg-raised",
      )}
    >
      <DateBlock
        iso={event.starts_at}
        timeZone={event.timezone}
        className="w-11"
      />
      <span className="flex min-w-0 flex-1 flex-col">
        <span className="truncate text-body font-semibold text-text">
          {event.title}
        </span>
        <span className="truncate text-caption text-text-2">
          {eventRowLine(event)}
        </span>
        <span className="tnum text-caption text-text-2">
          {formatCount(event.going_count)} {t("going")}
        </span>
      </span>
      <span className="relative size-14 shrink-0 overflow-hidden rounded-xl bg-raised">
        {event.cover_url ? (
          <Image
            src={event.cover_url}
            alt=""
            fill
            sizes="56px"
            className="object-cover"
          />
        ) : null}
      </span>
    </Link>
  );
}

const WEEK_CARD = "block rounded-2xl px-1 py-1 md:-mx-1 md:-my-1";

/** A fashion week card while it loads: the card's wrapper, its tile-shaped cover, name, line and counts. */
export function FashionWeekCardSkeleton({ tall = false }: { tall?: boolean }) {
  return (
    <div
      aria-hidden
      data-testid="fashion-week-card-skeleton"
      className={WEEK_CARD}
    >
      <SkeletonBlock
        className={clsx(
          TILE_ASPECT,
          "w-full rounded-2xl",
          tall && "max-w-[420px]",
        )}
      />
      <span className="mt-3 block px-1">
        <span className="flex h-[22px] items-center">
          <SkeletonBlock className="h-2.5 w-[120px] rounded-pill" />
        </span>
        <span className="mt-0.5 flex h-[18px] items-center">
          <SkeletonBlock className="h-2 w-[86px] rounded-pill" />
        </span>
      </span>
      <span className="mt-3 flex h-[22px] items-center px-1">
        <SkeletonBlock className="h-2 w-[110px] rounded-pill" />
      </span>
    </div>
  );
}

/**
 * A fashion week as a card: cover, name, city and dates, counts and View
 * Shows; a week with no runway and no event offers no View Shows (it would
 * lead to nothing), on the card in a list as in the week pane.
 */
export function FashionWeekCard({
  week,
  href,
  selected,
  paneSelected,
  onShowRunways,
  tall = false,
  className,
}: {
  week: FashionWeek;
  href?: string;
  selected?: boolean;
  /** The week the pane beside the list shows by default: lit from 880 only, where that pane is. */
  paneSelected?: boolean;
  /** Without a link, View Shows is a button that runs this. */
  onShowRunways?: () => void;
  /** The open week's own card in a wide pane: its cover keeps the tile shape and stops at 420 px wide. */
  tall?: boolean;
  className?: string;
}) {
  const t = useT();
  const viewShows = (
    <>
      {t("View Shows")}
      <ChevronRight size={14} aria-hidden />
    </>
  );
  const body = (
    <>
      <span
        className={clsx(
          TILE_ASPECT,
          "relative block w-full overflow-hidden rounded-2xl bg-raised",
          tall && "max-w-[420px]",
        )}
      >
        {week.cover_url ? (
          <Image
            src={week.cover_url}
            alt=""
            fill
            sizes="(max-width: 743px) 100vw, 800px"
            className="object-cover"
          />
        ) : null}
      </span>
      <span className="mt-3 block px-1">
        <span className="block font-display text-body-lg font-medium text-text">
          {week.name}
        </span>
        <span className="tnum mt-0.5 block text-caption text-text-2">
          {weekLine(week)}
        </span>
      </span>
      <span className="mt-3 flex items-center justify-between px-1">
        <span className="tnum text-micro text-text-2">{weekCounts(week)}</span>
        {!weekHasShows(week) ? null : href ? (
          <span className="inline-flex items-center gap-0.5 text-caption font-semibold text-text">
            {viewShows}
          </span>
        ) : onShowRunways ? (
          <Pressable
            type="button"
            onClick={onShowRunways}
            className="inline-flex cursor-pointer items-center gap-0.5 rounded-card px-1 py-0.5 text-caption font-semibold text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
          >
            {viewShows}
          </Pressable>
        ) : null}
      </span>
    </>
  );
  // From 744 the card's 4 px padding bleeds, so its cover sits on the
  // content edge and covers are one gap apart, as the tiles are.
  const classes = clsx(
    WEEK_CARD,
    "transition-colors duration-120 ease-standard motion-reduce:transition-none",
    href && "cursor-pointer hover:bg-hover active:bg-pressed",
    selected && "bg-raised",
    paneSelected && !selected && "min-[880px]:bg-raised",
    className,
  );
  return href ? (
    <Link
      href={href}
      data-testid="fashion-week-card"
      aria-current={selected ? "true" : undefined}
      data-pane-selected={paneSelected || undefined}
      className={classes}
    >
      {body}
    </Link>
  ) : (
    <div data-testid="fashion-week-card" className={classes}>
      {body}
    </div>
  );
}
