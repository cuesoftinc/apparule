"use client";

// Fashion Weeks (LV9 with LV10, pages.md D-7 `/app/fashion-weeks`): the weeks
// on the left, the chosen week with its runways and events on the right.
// Phone width shows one at a time. A list that is loading, empty or failed
// shows as a single centred column.
import clsx from "clsx";
import { Calendar, ChevronLeft } from "lucide-react";
import Link from "next/link";
import { useRef, useState } from "react";
import { AdsHeader } from "@/components/ads/AdsHeader";
import { AdsStateMessage } from "@/components/ads/AdsStateMessage";
import { ChoiceChip } from "@/components/ads/ChoiceChip";
import { Skeleton, SkeletonBlock } from "@/components/ui/Skeleton";
import { useFashionWeek, useFashionWeeks } from "@/controllers/use-events";
import type { Load } from "@/controllers/use-live";
import type { FashionWeek } from "@/models/entities/live";
import {
  EventRow,
  FashionWeekCard,
  LiveColumn,
  LiveTile,
  SectionHead,
  TileGrid,
} from "./live-parts";

const HOME = "/dashboard/fashion-weeks";

/** All, Upcoming, or one country of the listed weeks. */
type WeekFilter = "all" | "upcoming" | { country: string };

const sameFilter = (a: WeekFilter, b: WeekFilter): boolean =>
  typeof a === "string" || typeof b === "string"
    ? a === b
    : a.country === b.country;

/** All and Upcoming, then one chip per country the weeks are in, by name. */
function filtersOf(
  weeks: readonly FashionWeek[] | null,
): { key: WeekFilter; label: string }[] {
  const countries = [
    ...new Set((weeks ?? []).map((w) => w.country).filter(Boolean)),
  ].sort((a, b) => a.localeCompare(b));
  return [
    { key: "all", label: "All" },
    { key: "upcoming", label: "Upcoming" },
    ...countries.map((country) => ({ key: { country }, label: country })),
  ];
}

function matches(week: FashionWeek, filter: WeekFilter): boolean {
  if (filter === "all") return true;
  if (filter === "upcoming")
    return week.ends_on >= new Date().toISOString().slice(0, 10);
  return week.country === filter.country;
}

function Chips({
  weeks,
  filter,
  onChange,
  disabled,
}: {
  weeks: readonly FashionWeek[] | null;
  filter: WeekFilter;
  onChange: (next: WeekFilter) => void;
  disabled?: boolean;
}) {
  return (
    <div
      role="group"
      aria-label="Filter fashion weeks"
      className="-mt-1.5 flex gap-2 overflow-x-auto [scrollbar-width:none]"
    >
      {filtersOf(weeks).map((f) => (
        <ChoiceChip
          key={typeof f.key === "string" ? f.key : `country:${f.key.country}`}
          label={f.label}
          aria-disabled={disabled || undefined}
          tabIndex={disabled ? -1 : undefined}
          className={disabled ? "pointer-events-none" : undefined}
          selected={sameFilter(filter, f.key)}
          onClick={() => onChange(f.key)}
        />
      ))}
    </div>
  );
}

function ListSkeleton() {
  return (
    <div aria-hidden data-testid="fashion-weeks-skeleton" className="mt-4">
      {[0, 1].map((i) => (
        <div key={i} className={i ? "mt-6" : undefined}>
          <Skeleton kind="media" className="h-[140px] rounded-2xl" />
          <SkeletonBlock className="mt-3 h-2.5 w-[120px] rounded-pill" />
          <SkeletonBlock className="mt-3 h-2 w-[86px] rounded-pill" />
        </div>
      ))}
    </div>
  );
}

function PaneHeader({ title }: { title: string }) {
  return (
    <header className="grid h-[76px] grid-cols-[1fr_auto_1fr] items-center pt-4">
      <Link
        href={HOME}
        aria-label="Back to fashion weeks"
        className="grid size-10 cursor-pointer place-items-center rounded-pill text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
      >
        <ChevronLeft size={24} aria-hidden />
      </Link>
      <h1 className="text-body-lg font-bold text-text">{title}</h1>
      <span />
    </header>
  );
}

function PaneSkeleton() {
  return (
    <div aria-hidden data-testid="fashion-week-skeleton" className="mt-2">
      <Skeleton kind="media" className="h-[140px] rounded-2xl" />
      <SkeletonBlock className="mt-3 h-2.5 w-[120px] rounded-pill" />
      <SkeletonBlock className="mt-3 h-2 w-[86px] rounded-pill" />
      <div className="mt-6 grid grid-cols-2 gap-3">
        <Skeleton kind="media" className="h-[260px] rounded-2xl" />
        <Skeleton kind="media" className="h-[260px] rounded-2xl" />
      </div>
    </div>
  );
}

function WeekPane({
  state,
  onRetry,
}: {
  state: Load<FashionWeek | null>;
  onRetry: () => void;
}) {
  const [tab, setTab] = useState<"runways" | "events">("runways");
  const runwaysRef = useRef<HTMLElement>(null);
  const eventsRef = useRef<HTMLElement>(null);

  const go = (next: "runways" | "events") => {
    setTab(next);
    const reduced = window.matchMedia(
      "(prefers-reduced-motion: reduce)",
    ).matches;
    (next === "runways" ? runwaysRef : eventsRef).current?.scrollIntoView({
      behavior: reduced ? "auto" : "smooth",
      block: "start",
    });
  };

  const week = state.status === "ready" ? state.data : null;
  return (
    <div
      data-testid="fashion-week"
      data-state={state.status === "ready" && !week ? "denied" : state.status}
      className="flex min-h-screen flex-col px-4"
    >
      <PaneHeader title="Fashion Week" />
      {state.status === "loading" ? <PaneSkeleton /> : null}
      {state.status === "error" ? (
        <AdsStateMessage
          bodyClassName="max-w-[280px]"
          kind={state.offline ? "offline" : "error"}
          className="my-auto"
          title="Couldn't load this fashion week"
          body="Check your connection and try again."
          actionLabel="Try Again"
          onAction={onRetry}
        />
      ) : null}
      {state.status === "denied" || (state.status === "ready" && !week) ? (
        <AdsStateMessage
          bodyClassName="max-w-[280px]"
          kind="denied"
          icon={Calendar}
          className="my-auto"
          title="This fashion week isn't listed"
          body="It may have been removed."
          actionLabel="Browse Fashion Weeks"
          actionHref={HOME}
        />
      ) : null}
      {week ? (
        <>
          <FashionWeekCard week={week} onShowRunways={() => go("runways")} />
          {(week.runways?.length ?? 0) + (week.events?.length ?? 0) === 0 ? (
            <AdsStateMessage
              bodyClassName="max-w-[280px]"
              kind="empty"
              icon={Calendar}
              className="mt-16"
              title="No runways or events yet"
              body="Designers add their shows here as the dates get closer."
              actionLabel="Browse Fashion Weeks"
              actionHref={HOME}
            />
          ) : (
            <>
              <div role="group" aria-label="Show" className="mt-4 flex gap-2">
                <ChoiceChip
                  label="Runways"
                  selected={tab === "runways"}
                  onClick={() => go("runways")}
                />
                <ChoiceChip
                  label="Events"
                  selected={tab === "events"}
                  onClick={() => go("events")}
                />
              </div>
              <section
                ref={runwaysRef}
                aria-label="Runways"
                className="scroll-mt-4"
              >
                {week.runways && week.runways.length > 0 ? (
                  <TileGrid label="Runways">
                    {week.runways.map((s) => (
                      <div role="listitem" key={s.id}>
                        <LiveTile source={{ kind: "upcoming", stream: s }} />
                      </div>
                    ))}
                  </TileGrid>
                ) : (
                  <p className="px-1 py-8 text-center text-body text-text-2">
                    No runways yet
                  </p>
                )}
              </section>
              <section
                ref={eventsRef}
                aria-label="Events"
                className="scroll-mt-4"
              >
                <SectionHead
                  title="Events"
                  actionLabel="See All"
                  href={`/dashboard/events?week=${week.slug}`}
                />
                {week.events && week.events.length > 0 ? (
                  <ul className="mt-2 flex flex-col" aria-label="Events">
                    {week.events.map((event) => (
                      <li key={event.id}>
                        <EventRow
                          event={event}
                          href={`/dashboard/events/${event.id}`}
                        />
                      </li>
                    ))}
                  </ul>
                ) : (
                  <p className="px-1 py-8 text-center text-body text-text-2">
                    No events yet
                  </p>
                )}
              </section>
            </>
          )}
        </>
      ) : null}
    </div>
  );
}

export function FashionWeeksScreen({
  selectedSlug,
}: {
  selectedSlug?: string;
}) {
  const list = useFashionWeeks();
  const [filter, setFilter] = useState<WeekFilter>("all");
  const weeks = list.state.status === "ready" ? list.state.data : null;
  const shown = weeks?.filter((w) => matches(w, filter)) ?? [];
  const slug = selectedSlug ?? shown[0]?.slug ?? null;
  const detail = useFashionWeek(slug);

  if (weeks && weeks.length === 0 && !selectedSlug) {
    return (
      <LiveColumn testId="fashion-weeks" state="empty">
        <AdsHeader
          title="Fashion Weeks"
          backHref="/dashboard/live"
          backLabel="Back to runways"
        />
        <AdsStateMessage
          bodyClassName="max-w-[280px]"
          kind="empty"
          icon={Calendar}
          className="my-auto"
          title="No fashion weeks listed yet"
          body="We are adding Nigerian and African fashion weeks. Check back soon."
          actionLabel="Browse Events"
          actionHref="/dashboard/events"
        />
      </LiveColumn>
    );
  }
  if (list.state.status !== "ready" && !selectedSlug) {
    return (
      <LiveColumn testId="fashion-weeks" state={list.state.status}>
        <AdsHeader
          title="Fashion Weeks"
          backHref="/dashboard/live"
          backLabel="Back to runways"
        />
        {list.state.status === "loading" ? (
          <>
            <Chips
              weeks={null}
              filter="all"
              onChange={() => undefined}
              disabled
            />
            <ListSkeleton />
          </>
        ) : null}
        {list.state.status === "error" ? (
          <AdsStateMessage
            bodyClassName="max-w-[280px]"
            kind={list.state.offline ? "offline" : "error"}
            className="my-auto"
            title="Couldn't load fashion weeks"
            body="Check your connection and try again."
            actionLabel="Try Again"
            onAction={list.reload}
          />
        ) : null}
      </LiveColumn>
    );
  }

  return (
    <div
      data-testid="fashion-weeks"
      data-state="ready"
      className="flex min-h-screen w-full"
    >
      <section
        aria-label="Fashion weeks"
        className={clsx(
          "flex w-full flex-col px-4 min-[768px]:w-[339px] min-[768px]:shrink-0 min-[1264px]:w-[382px]",
          selectedSlug && "hidden md:flex",
        )}
      >
        <AdsHeader
          title="Fashion Weeks"
          backHref="/dashboard/live"
          backLabel="Back to runways"
        />
        <Chips weeks={weeks} filter={filter} onChange={setFilter} />
        {list.state.status === "loading" ? <ListSkeleton /> : null}
        {list.state.status === "error" ? (
          <AdsStateMessage
            bodyClassName="max-w-[280px]"
            kind={list.state.offline ? "offline" : "error"}
            className="mt-16"
            title="Couldn't load fashion weeks"
            body="Check your connection and try again."
            actionLabel="Try Again"
            onAction={list.reload}
          />
        ) : null}
        {weeks ? (
          <>
            <ul className="mt-4 flex flex-col gap-4" aria-label="Fashion weeks">
              {shown.map((week) => (
                <li key={week.id}>
                  <FashionWeekCard
                    week={week}
                    href={`${HOME}/${week.slug}`}
                    selected={week.slug === slug}
                  />
                </li>
              ))}
            </ul>
            {shown.length === 0 ? (
              <p className="px-2 py-16 text-center text-body text-text-2">
                No fashion weeks match this filter
              </p>
            ) : null}
            <p className="mt-6 px-1 text-micro text-text-2">
              Dates come from each organiser&rsquo;s public calendar.
            </p>
          </>
        ) : null}
      </section>
      <section
        aria-label="Fashion week detail"
        className={clsx("min-w-0 flex-1", !selectedSlug && "hidden md:block")}
      >
        <WeekPane state={detail.state} onRetry={detail.reload} />
      </section>
    </div>
  );
}
