"use client";

// Runways (LV1, pages.md D-7 `/app/live`): the chips, Live Now, Upcoming and
// Replays as tiles, then the Fashion Weeks. Loading, empty and error replace
// the page below the header. From 744 it is a desktop page on the scaffold:
// the title at the content edge, the tiles a grid across the column and the
// fashion weeks side by side; states centre in the space left. Under 744
// the phone layout is kept as drawn.
import clsx from "clsx";
import { Radio } from "lucide-react";
import { useState, type ReactNode } from "react";
import { AdsStateMessage } from "@/components/ads/AdsStateMessage";
import { ChoiceChip } from "@/components/ads/ChoiceChip";
import { CapabilityState } from "@/components/ui/CapabilityState";
import { Skeleton, SkeletonBlock } from "@/components/ui/Skeleton";
import { useCapability } from "@/controllers/use-capabilities";
import { useRunways, type RunwaysData } from "@/controllers/use-live";
import {
  AppPage,
  PageBody,
  PageToolbar,
} from "@/components/dashboard/page-scaffold";
import { FashionWeekCard, LiveTile, SectionHead, TileGrid } from "./live-parts";
import { LIVE_PHONE_COLUMN, LivePageHeader, LiveState } from "./live-page";

type Filter = "all" | "live" | "upcoming" | "replays";

const FILTERS: { key: Filter; label: string }[] = [
  { key: "all", label: "All" },
  { key: "live", label: "Live Now" },
  { key: "upcoming", label: "Upcoming" },
  { key: "replays", label: "Replays" },
];

// Live Now and Upcoming tiles open the live viewer, which needs the live
// provider; Replays are finished recordings opened as posts and stay.
const NEEDS_LIVE: Filter[] = ["live", "upcoming"];

const NONE: Record<Exclude<Filter, "all">, string> = {
  live: "Nobody is live right now",
  upcoming: "No upcoming runways yet",
  replays: "No replays yet",
};

function Chips({
  filter,
  onChange,
  disabled,
  liveOn = true,
}: {
  filter: Filter;
  onChange: (next: Filter) => void;
  disabled?: boolean;
  liveOn?: boolean;
}) {
  return (
    <div
      role="group"
      aria-label="Filter runways"
      className="-mt-1.5 flex gap-2 overflow-x-auto [scrollbar-width:none] md:mt-0"
    >
      {FILTERS.filter((f) => liveOn || !NEEDS_LIVE.includes(f.key)).map((f) => (
        <ChoiceChip
          key={f.key}
          label={f.label}
          selected={filter === f.key}
          aria-disabled={disabled || undefined}
          tabIndex={disabled ? -1 : undefined}
          className={disabled ? "pointer-events-none" : undefined}
          onClick={() => onChange(f.key)}
        />
      ))}
    </div>
  );
}

function RunwaysSkeleton() {
  // Mirrors the loaded page: a section head, the tile grid, then the weeks.
  const head = "flex items-center md:min-h-10";
  return (
    <div
      aria-hidden
      data-testid="runways-skeleton"
      className="mt-6 px-4 md:mt-0 md:px-0"
    >
      <div className={head}>
        <SkeletonBlock className="h-2.5 w-[68px] rounded-pill" />
      </div>
      {/* One row of tiles at any column count: later rows take no height. */}
      <div className="mt-4 grid grid-cols-2 gap-3 md:grid-cols-[repeat(auto-fill,minmax(212px,1fr))] md:gap-x-4 md:gap-y-0 md:grid-rows-[auto] md:overflow-hidden md:[grid-auto-rows:0]">
        {[0, 1, 2, 3, 4].map((i) => (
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
      <div className={clsx(head, "mt-6 md:mt-8")}>
        <SkeletonBlock className="h-2.5 w-[86px] rounded-pill" />
      </div>
      {/* The week cards: cover, name, line and counts, one gap apart. */}
      <div className="mt-4 grid gap-4 md:grid-cols-2 lg:grid-cols-3">
        {[0, 1, 2].map((i) => (
          <div
            key={i}
            className={clsx(
              i === 1 && "max-md:hidden",
              i === 2 && "max-lg:hidden",
            )}
          >
            <Skeleton kind="media" className="h-[140px] rounded-2xl" />
            <SkeletonBlock className="mt-3 hidden h-2.5 w-[120px] rounded-pill md:block" />
            <SkeletonBlock className="mt-3 hidden h-2 w-[86px] rounded-pill md:block" />
            <SkeletonBlock className="mt-3 hidden h-2 w-[110px] rounded-pill md:block" />
          </div>
        ))}
      </div>
    </div>
  );
}

function Loaded({
  data,
  filter,
  onFilter,
  liveOn,
}: {
  data: RunwaysData;
  filter: Filter;
  onFilter: (next: Filter) => void;
  liveOn: boolean;
}) {
  const { now, upcoming, replays } = data.home;
  const all = filter === "all";
  const sections: {
    key: Exclude<Filter, "all">;
    title: string;
    count: number;
    tiles: ReactNode;
  }[] = [
    {
      key: "live",
      title: "Live Now",
      count: now.length,
      tiles: now.map((s) => (
        <div role="listitem" key={s.id}>
          <LiveTile source={{ kind: "live", stream: s }} />
        </div>
      )),
    },
    {
      key: "upcoming",
      title: "Upcoming",
      count: upcoming.length,
      tiles: upcoming.map((s) => (
        <div role="listitem" key={s.id}>
          <LiveTile source={{ kind: "upcoming", stream: s }} />
        </div>
      )),
    },
    {
      key: "replays",
      title: "Replays",
      count: replays.length,
      tiles: replays.map((r) => (
        <div role="listitem" key={r.id}>
          <LiveTile source={{ kind: "replay", replay: r }} />
        </div>
      )),
    },
  ];
  return (
    <>
      <PageToolbar label="Runways filters" className="max-md:px-4">
        <Chips filter={filter} onChange={onFilter} liveOn={liveOn} />
      </PageToolbar>
      <PageBody className="px-4 pb-10 md:px-0 md:pb-0 md:[&>section:first-of-type>div:first-child]:mt-0">
        {!liveOn && filter !== "replays" ? (
          <CapabilityState name="live" className="py-8" />
        ) : null}
        {sections
          .filter((s) => liveOn || !NEEDS_LIVE.includes(s.key))
          .filter((s) => (all ? s.count > 0 : filter === s.key))
          .map((s) => (
            <section key={s.key} aria-label={s.title}>
              <SectionHead
                title={s.title}
                actionLabel={all ? "See All" : undefined}
                onAction={all ? () => onFilter(s.key) : undefined}
              />
              {s.count > 0 ? (
                <TileGrid label={s.title}>{s.tiles}</TileGrid>
              ) : (
                <p className="px-1 py-8 text-center text-body text-text-2">
                  {NONE[s.key]}
                </p>
              )}
            </section>
          ))}
        {all && data.weeks.length > 0 ? (
          <section aria-label="Fashion Weeks">
            <SectionHead
              title="Fashion Weeks"
              actionLabel="See All"
              href="/dashboard/fashion-weeks"
            />
            {/* A phone shows the next week; wider screens a row of them. */}
            <ul className="mt-3 grid gap-4 md:mt-4 md:grid-cols-2 lg:grid-cols-3">
              {data.weeks.slice(0, 3).map((week, i) => (
                <li
                  key={week.id}
                  className={
                    i === 0
                      ? undefined
                      : i === 1
                        ? "max-md:hidden"
                        : "max-lg:hidden"
                  }
                >
                  <FashionWeekCard
                    week={week}
                    href={`/dashboard/fashion-weeks/${week.slug}`}
                  />
                </li>
              ))}
            </ul>
          </section>
        ) : null}
      </PageBody>
    </>
  );
}

const initialFilter = (show: string | undefined): Filter =>
  show === "live" || show === "upcoming" || show === "replays" ? show : "all";

export function RunwaysScreen({ initial }: { initial?: string }) {
  const { state, reload } = useRunways();
  const liveOn = useCapability("live");
  const [picked, setFilter] = useState<Filter>(initialFilter(initial));
  const filter = !liveOn && NEEDS_LIVE.includes(picked) ? "all" : picked;

  const noRunways =
    state.status === "ready" &&
    (liveOn
      ? state.data.home.now.length + state.data.home.upcoming.length
      : 0) +
      state.data.home.replays.length ===
      0 &&
    state.data.weeks.length === 0;

  return (
    <AppPage
      className={
        state.status === "error" || noRunways ? LIVE_PHONE_COLUMN : undefined
      }
    >
      <div
        data-testid="runways"
        data-state={noRunways ? "empty" : state.status}
        className="flex flex-1 flex-col"
      >
        <LivePageHeader
          title="Runways"
          back={{ label: "Back to Explore", href: "/dashboard/explore" }}
        />
        {state.status === "loading" ? (
          <>
            <PageToolbar label="Runways filters" className="max-md:px-4">
              <Chips filter="all" onChange={() => undefined} disabled />
            </PageToolbar>
            <PageBody>
              <RunwaysSkeleton />
            </PageBody>
          </>
        ) : null}
        {state.status === "error" ? (
          <LiveState>
            <AdsStateMessage
              bodyClassName="max-w-[280px]"
              kind={state.offline ? "offline" : "error"}
              title="Couldn't load runways"
              body="Check your connection and try again."
              actionLabel="Try Again"
              onAction={reload}
            />
          </LiveState>
        ) : null}
        {noRunways && !liveOn ? (
          <LiveState>
            <CapabilityState name="live" className="py-0" />
          </LiveState>
        ) : null}
        {noRunways && liveOn ? (
          <LiveState>
            <AdsStateMessage
              bodyClassName="max-w-[280px]"
              kind="empty"
              icon={Radio}
              title="No runways right now"
              body="Live shows and events from designers you follow appear here."
              actionLabel="Browse Fashion Weeks"
              actionHref="/dashboard/fashion-weeks"
            />
          </LiveState>
        ) : null}
        {state.status === "ready" && !noRunways ? (
          <Loaded
            data={state.data}
            filter={filter}
            onFilter={setFilter}
            liveOn={liveOn}
          />
        ) : null}
      </div>
    </AppPage>
  );
}
