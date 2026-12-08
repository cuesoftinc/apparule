"use client";

// Fashion Weeks (LV9 with LV10, pages.md D-7 `/app/fashion-weeks`): the weeks
// on the left, the chosen week with its runways and events on the right. On
// the desktop scaffold the two sit side by side from 880 (the split-page
// threshold), loading included; under it one shows at a time, the week on
// its own route with its own title row. A list that is empty or failed takes
// the whole body, its state centred in the space left. Under 744 the phone
// layout is kept as drawn.
import clsx from "clsx";
import { Calendar } from "lucide-react";
import { useRef, useState } from "react";
import { AdsStateMessage } from "@/components/ads/AdsStateMessage";
import { AppPage, PageToolbar } from "@/components/dashboard/page-scaffold";
import { ChoiceChip } from "@/components/ads/ChoiceChip";
import { Skeleton, SkeletonBlock } from "@/components/ui/Skeleton";
import { useFashionWeek, useFashionWeeks } from "@/controllers/use-events";
import type { Load } from "@/controllers/use-live";
import type { FashionWeek } from "@/models/entities/live";
import {
  EventRow,
  FashionWeekCard,
  LiveTile,
  SectionHead,
  TileGrid,
} from "./live-parts";
import {
  ItemTitleRow,
  LIVE_PHONE_COLUMN,
  LivePageHeader,
  LiveState,
  SPLIT_LIST,
} from "./live-page";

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
      className="-mt-1.5 flex gap-2 overflow-x-auto [scrollbar-width:none] md:mt-0"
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
  // Mirrors the cards: cover, name, line and counts, one gap apart (two
  // across from 744 to 879, where the list has the width to itself).
  return (
    <div
      aria-hidden
      data-testid="fashion-weeks-skeleton"
      className="mt-4 md:mt-0 md:grid md:grid-cols-2 md:gap-4 min-[880px]:flex min-[880px]:flex-col"
    >
      {[0, 1].map((i) => (
        <div key={i} className={i ? "mt-6 md:mt-0" : undefined}>
          <Skeleton kind="media" className="h-[140px] rounded-2xl" />
          <SkeletonBlock className="mt-3 h-2.5 w-[120px] rounded-pill" />
          <SkeletonBlock className="mt-3 h-2 w-[86px] rounded-pill" />
          <SkeletonBlock className="mt-3 hidden h-2 w-[110px] rounded-pill md:block" />
        </div>
      ))}
    </div>
  );
}

function PaneSkeleton() {
  return (
    <div
      aria-hidden
      data-testid="fashion-week-skeleton"
      className="mt-2 md:mt-0"
    >
      <Skeleton kind="media" className="h-[140px] rounded-2xl md:h-[240px]" />
      <SkeletonBlock className="mt-3 h-2.5 w-[120px] rounded-pill" />
      <SkeletonBlock className="mt-3 h-2 w-[86px] rounded-pill" />
      <div className="mt-6 grid grid-cols-2 gap-3 md:grid-cols-[repeat(auto-fill,minmax(212px,1fr))] md:grid-rows-[auto] md:gap-x-4 md:gap-y-0 md:overflow-hidden md:[grid-auto-rows:0]">
        {[0, 1, 2, 3].map((i) => (
          <Skeleton
            key={i}
            kind="media"
            className={clsx(
              "h-[260px] rounded-2xl md:aspect-[4/5] md:h-auto",
              i > 1 && "max-md:hidden",
            )}
          />
        ))}
      </div>
    </div>
  );
}

function WeekPane({
  state,
  onRetry,
  own,
}: {
  state: Load<FashionWeek | null>;
  onRetry: () => void;
  /** The week's own route: its title row is the page's under 880. */
  own: boolean;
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
  const shows = (week?.runways?.length ?? 0) + (week?.events?.length ?? 0);
  return (
    <div
      data-testid="fashion-week"
      data-state={state.status === "ready" && !week ? "denied" : state.status}
      className="flex min-h-screen flex-col px-4 md:min-h-0 md:flex-1 md:px-0 min-[880px]:shrink-0 min-[880px]:grow"
    >
      {own ? (
        <ItemTitleRow
          title="Fashion Week"
          back={{ label: "Back to fashion weeks", href: HOME }}
        />
      ) : null}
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
          <FashionWeekCard
            week={week}
            tall
            // View Shows only where there are shows to jump to
            onShowRunways={shows > 0 ? () => go("runways") : undefined}
          />
          {shows === 0 ? (
            <AdsStateMessage
              bodyClassName="max-w-[280px]"
              kind="empty"
              icon={Calendar}
              className="mt-16 md:my-auto"
              title="No runways or events yet"
              body="Designers add their shows here as the dates get closer."
              actionLabel="Browse Events"
              actionHref="/dashboard/events"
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
                  <ul
                    // two rows across where the pane is wide enough, and
                    // only with two or more: one row keeps the whole width
                    className={clsx(
                      "mt-2 flex flex-col",
                      week.events.length > 1 &&
                        "md:grid md:grid-cols-2 md:gap-x-6 min-[880px]:flex xl:grid",
                    )}
                    aria-label="Events"
                  >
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
  const status = list.state.status;
  const weeks = status === "ready" ? list.state.data : null;
  const shown = weeks?.filter((w) => matches(w, filter)) ?? [];
  const slug = selectedSlug ?? shown[0]?.slug ?? null;
  const detail = useFashionWeek(slug);

  const none = weeks !== null && weeks.length === 0;
  const unmatched = weeks !== null && !none && shown.length === 0;
  // The page is one state (no list, no pane) when the list failed, is
  // empty or the filter matches nothing, and no week is in the address;
  // loading draws the split.
  const listless = !selectedSlug && (status === "error" || none || unmatched);
  // The chips show with the list and while it loads (off), and with a
  // filter that matches nothing so another can be picked; a failed or
  // empty list drops them, as Runways and Events do.
  const chips = status === "loading" || (weeks !== null && !none);

  return (
    <AppPage
      fill={!listless}
      className={listless ? LIVE_PHONE_COLUMN : undefined}
    >
      <div
        data-testid="fashion-weeks"
        data-state={weeks ? (none ? "empty" : "ready") : status}
        className="flex min-h-0 flex-1 flex-col"
      >
        {/* On a week's own route under 880 the week is the page. */}
        <div
          className={clsx(
            "flex shrink-0 flex-col",
            selectedSlug && "hidden min-[880px]:flex",
          )}
        >
          <LivePageHeader
            title="Fashion Weeks"
            back={{ label: "Back to runways", href: "/dashboard/live" }}
          />
          {chips ? (
            <PageToolbar className="max-md:px-4">
              <Chips
                weeks={weeks}
                filter={weeks ? filter : "all"}
                onChange={setFilter}
                disabled={!weeks}
              />
            </PageToolbar>
          ) : null}
        </div>
        {listless && status === "error" ? (
          <LiveState>
            <AdsStateMessage
              bodyClassName="max-w-[280px]"
              kind={list.state.offline ? "offline" : "error"}
              title="Couldn't load fashion weeks"
              body="Check your connection and try again."
              actionLabel="Try Again"
              onAction={list.reload}
            />
          </LiveState>
        ) : null}
        {listless && none ? (
          <LiveState>
            <AdsStateMessage
              bodyClassName="max-w-[280px]"
              kind="empty"
              icon={Calendar}
              title="No fashion weeks listed yet"
              body="We are adding Nigerian and African fashion weeks. Check back soon."
              actionLabel="Browse Events"
              actionHref="/dashboard/events"
            />
          </LiveState>
        ) : null}
        {listless && unmatched ? (
          <LiveState>
            <AdsStateMessage
              bodyClassName="max-w-[280px]"
              kind="empty"
              icon={Calendar}
              title="No fashion weeks match this filter"
              body="Try another country, or see every week."
              actionLabel="Show All Fashion Weeks"
              onAction={() => setFilter("all")}
            />
          </LiveState>
        ) : null}
        {listless ? null : (
          <div
            data-testid="fashion-weeks-split"
            className={clsx(
              "flex min-h-0 w-full flex-1 min-[880px]:gap-8",
              // on an item's own route under 880 the header is hidden
              selectedSlug ? "min-[880px]:mt-6" : "md:mt-6",
            )}
          >
            <section
              aria-label="Fashion weeks"
              data-testid="fashion-weeks-list-pane"
              className={clsx(
                "w-full px-4 md:px-0",
                SPLIT_LIST,
                selectedSlug && "hidden min-[880px]:block",
              )}
            >
              {status === "loading" ? <ListSkeleton /> : null}
              {status === "error" ? (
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
                  <ul
                    className="mt-4 flex flex-col gap-4 md:mt-0 md:grid md:grid-cols-2 min-[880px]:flex"
                    aria-label="Fashion weeks"
                  >
                    {shown.map((week) => (
                      <li key={week.id}>
                        <FashionWeekCard
                          week={week}
                          href={`${HOME}/${week.slug}`}
                          selected={week.slug === selectedSlug}
                          paneSelected={!selectedSlug && week.slug === slug}
                        />
                      </li>
                    ))}
                  </ul>
                  {shown.length === 0 ? (
                    <p className="px-2 py-16 text-center text-body text-text-2">
                      No fashion weeks match this filter
                    </p>
                  ) : null}
                  <p className="mt-6 px-1 text-micro text-text-2 min-[880px]:pb-6">
                    Dates come from each organiser&rsquo;s public calendar.
                  </p>
                </>
              ) : null}
            </section>
            <section
              aria-label="Fashion week detail"
              data-testid="fashion-week-pane"
              className={clsx(
                "min-w-0 flex-1 min-[880px]:overflow-y-auto",
                selectedSlug
                  ? "flex flex-col"
                  : "hidden min-[880px]:flex min-[880px]:flex-col",
              )}
            >
              <WeekPane
                state={
                  status === "loading" && !selectedSlug
                    ? { status: "loading" }
                    : detail.state
                }
                onRetry={detail.reload}
                own={Boolean(selectedSlug)}
              />
            </section>
          </div>
        )}
      </div>
    </AppPage>
  );
}
