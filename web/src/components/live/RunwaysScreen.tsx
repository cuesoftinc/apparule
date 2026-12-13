"use client";

// Runways (LV1, pages.md D-7 `/app/live`): the chips, Live Now, Upcoming and
// Replays as tiles, then the Fashion Weeks. Loading, empty and error replace
// the page below the header. From 744 it is a desktop page on the scaffold:
// the title at the content edge, the tiles a grid across the column and the
// fashion weeks side by side; states centre in the space left. Under 744
// the phone layout is kept as drawn.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { Radio } from "@/components/icons";
import { useState, type ReactNode } from "react";
import { AdsStateMessage } from "@/components/ads/AdsStateMessage";
import { ChipGroup } from "@/components/ui/ChipGroup";
import { CapabilityState } from "@/components/ui/CapabilityState";
import { useCapability } from "@/controllers/use-capabilities";
import { useRunways, type RunwaysData } from "@/controllers/use-live";
import {
  AppPage,
  PageBody,
  PageToolbar,
} from "@/components/dashboard/page-scaffold";
import {
  FashionWeekCard,
  FashionWeekCardSkeleton,
  LiveEventTile,
  SECTION_HEAD,
  SectionHeadSkeleton,
  TileGrid,
  TileGridSkeleton,
} from "./live-parts";
import { LIVE_PHONE_COLUMN, LiveState } from "./live-page";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { SectionHead } from "@/components/ui/SectionHead";

type Filter = "all" | "live" | "upcoming" | "replays";

const FILTERS: { key: Filter; label: string }[] = [
  { key: "all", label: N_("All") },
  { key: "live", label: N_("Live Now") },
  { key: "upcoming", label: N_("Upcoming") },
  { key: "replays", label: N_("Replays") },
];

// Live Now and Upcoming tiles open the live viewer, which needs the live
// provider; Replays are finished recordings opened as posts and stay.
const NEEDS_LIVE: Filter[] = ["live", "upcoming"];

const NONE: Record<Exclude<Filter, "all">, string> = {
  live: N_("Nobody is live right now"),
  upcoming: N_("No upcoming runways yet"),
  replays: N_("No replays yet"),
};

function RunwayFilterChips({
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
  const t = useT();
  return (
    <ChipGroup
      label={t("Filter runways")}
      className="-mt-1.5 md:mt-0"
      options={FILTERS.filter((f) => liveOn || !NEEDS_LIVE.includes(f.key)).map(
        (f) => ({ key: f.key, label: f.label, value: f.key }),
      )}
      isSelected={(value) => filter === value}
      onSelect={onChange}
      disabled={disabled}
    />
  );
}

/** The page body, loaded or loading: the first section head sits on the toolbar from 744. */
const BODY =
  "px-page pb-10 md:px-0 md:pb-0 md:[&>section:first-of-type>div:first-child]:mt-0 md:[&>[data-testid=runways-skeleton]>div:first-child]:mt-0";

/** The Fashion Weeks row: a phone shows the next week; wider screens a row of them. */
const WEEKS_ROW = "mt-3 grid gap-4 md:mt-4 md:grid-cols-2 lg:grid-cols-3";

const weekSlot = (i: number) =>
  i === 0 ? undefined : i === 1 ? "max-md:hidden" : "max-lg:hidden";

function RunwaysSkeleton() {
  // The loaded page's own parts as skeletons: a section head, the tile grid,
  // a section head, the week row.
  return (
    <div aria-hidden data-testid="runways-skeleton">
      <SectionHeadSkeleton />
      <TileGridSkeleton />
      <SectionHeadSkeleton />
      <ul className={WEEKS_ROW}>
        {[0, 1, 2].map((i) => (
          <li key={i} className={weekSlot(i)}>
            <FashionWeekCardSkeleton />
          </li>
        ))}
      </ul>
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
  const t = useT();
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
      title: N_("Live Now"),
      count: now.length,
      tiles: now.map((s) => (
        <div role="listitem" key={s.id}>
          <LiveEventTile source={{ kind: "live", stream: s }} />
        </div>
      )),
    },
    {
      key: "upcoming",
      title: N_("Upcoming"),
      count: upcoming.length,
      tiles: upcoming.map((s) => (
        <div role="listitem" key={s.id}>
          <LiveEventTile source={{ kind: "upcoming", stream: s }} />
        </div>
      )),
    },
    {
      key: "replays",
      title: N_("Replays"),
      count: replays.length,
      tiles: replays.map((r) => (
        <div role="listitem" key={r.id}>
          <LiveEventTile source={{ kind: "replay", replay: r }} />
        </div>
      )),
    },
  ];
  return (
    <>
      <PageToolbar label={t("Runways filters")} className="max-md:px-page">
        <RunwayFilterChips
          filter={filter}
          onChange={onFilter}
          liveOn={liveOn}
        />
      </PageToolbar>
      <PageBody className={BODY}>
        {!liveOn && filter !== "replays" ? (
          <CapabilityState name="live" className="py-8" />
        ) : null}
        {sections
          .filter((s) => liveOn || !NEEDS_LIVE.includes(s.key))
          .filter((s) => (all ? s.count > 0 : filter === s.key))
          .map((s) => (
            <section key={s.key} aria-label={s.title}>
              <SectionHead
                variant="display"
                className={SECTION_HEAD}
                title={s.title}
                seeAll={all ? { onClick: () => onFilter(s.key) } : undefined}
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
          <section aria-label={t("Fashion Weeks")}>
            <SectionHead
              variant="display"
              className={SECTION_HEAD}
              title={t("Fashion Weeks")}
              seeAll={{ href: "/dashboard/fashion-weeks" }}
            />
            <ul className={WEEKS_ROW}>
              {data.weeks.slice(0, 3).map((week, i) => (
                <li key={week.id} className={weekSlot(i)}>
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
  const t = useT();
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
        <PageHeader
          title={t("Runways")}
          back={{ label: N_("Back to Explore"), href: "/dashboard/explore" }}
        />
        {state.status === "loading" ? (
          <>
            <PageToolbar
              label={t("Runways filters")}
              className="max-md:px-page"
            >
              <RunwayFilterChips
                filter="all"
                onChange={() => undefined}
                disabled
              />
            </PageToolbar>
            <PageBody className={BODY}>
              <RunwaysSkeleton />
            </PageBody>
          </>
        ) : null}
        {state.status === "error" ? (
          <LiveState>
            <AdsStateMessage
              bodyClassName="max-w-[280px]"
              kind={state.offline ? "offline" : "error"}
              title={t("Couldn't load runways")}
              body={t("Check your connection and try again.")}
              actionLabel={t("Try Again")}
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
              title={t("No runways right now")}
              body={t(
                "Live shows and events from designers you follow appear here.",
              )}
              actionLabel={t("Browse Fashion Weeks")}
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
