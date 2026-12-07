"use client";

// Runways (LV1, pages.md D-7 `/app/live`): the chips, Live Now, Upcoming and
// Replays as tiles, then the Fashion Weeks. Loading, empty and error replace
// the page below the header.
import { Radio } from "lucide-react";
import { useState, type ReactNode } from "react";
import { AdsHeader } from "@/components/ads/AdsHeader";
import { AdsStateMessage } from "@/components/ads/AdsStateMessage";
import { ChoiceChip } from "@/components/ads/ChoiceChip";
import { CapabilityState } from "@/components/ui/CapabilityState";
import { Skeleton, SkeletonBlock } from "@/components/ui/Skeleton";
import { useCapability } from "@/controllers/use-capabilities";
import { useRunways, type RunwaysData } from "@/controllers/use-live";
import {
  FashionWeekCard,
  LiveColumn,
  LiveTile,
  SectionHead,
  TileGrid,
} from "./live-parts";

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
      className="-mt-1.5 flex gap-2 overflow-x-auto [scrollbar-width:none]"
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
  return (
    <div aria-hidden data-testid="runways-skeleton" className="mt-6">
      <SkeletonBlock className="h-2.5 w-[68px] rounded-pill" />
      <div className="mt-4 grid grid-cols-2 gap-3">
        <Skeleton kind="media" className="h-[260px] rounded-2xl" />
        <Skeleton kind="media" className="h-[260px] rounded-2xl" />
      </div>
      <SkeletonBlock className="mt-6 h-2.5 w-[86px] rounded-pill" />
      <Skeleton kind="media" className="mt-4 h-[140px] rounded-2xl" />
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
      <Chips filter={filter} onChange={onFilter} liveOn={liveOn} />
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
          <FashionWeekCard
            className="mt-3"
            week={data.weeks[0]}
            href={`/dashboard/fashion-weeks/${data.weeks[0].slug}`}
          />
        </section>
      ) : null}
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
    <LiveColumn testId="runways" state={noRunways ? "empty" : state.status}>
      <AdsHeader
        title="Runways"
        backHref="/dashboard/explore"
        backLabel="Back to Explore"
      />
      {state.status === "loading" ? (
        <>
          <Chips filter="all" onChange={() => undefined} disabled />
          <RunwaysSkeleton />
        </>
      ) : null}
      {state.status === "error" ? (
        <AdsStateMessage
          bodyClassName="max-w-[280px]"
          kind={state.offline ? "offline" : "error"}
          className="my-auto"
          title="Couldn't load runways"
          body="Check your connection and try again."
          actionLabel="Try Again"
          onAction={reload}
        />
      ) : null}
      {noRunways && !liveOn ? <CapabilityState name="live" /> : null}
      {noRunways && liveOn ? (
        <AdsStateMessage
          bodyClassName="max-w-[280px]"
          kind="empty"
          icon={Radio}
          className="my-auto"
          title="No runways right now"
          body="Live shows and events from designers you follow appear here."
          actionLabel="Browse Fashion Weeks"
          actionHref="/dashboard/fashion-weeks"
        />
      ) : null}
      {state.status === "ready" && !noRunways ? (
        <Loaded
          data={state.data}
          filter={filter}
          onFilter={setFilter}
          liveOn={liveOn}
        />
      ) : null}
    </LiveColumn>
  );
}
