"use client";

// Events (LV11 with LV6, pages.md D-7 `/app/events`): the list on the left,
// the chosen event on the right. Phone width shows one at a time. A list that
// is loading, empty or failed shows as a single centred column.
import clsx from "clsx";
import { Calendar } from "lucide-react";
import { useCallback, useState } from "react";
import { AdsHeader, AdsHeaderAction } from "@/components/ads/AdsHeader";
import { AdsStateMessage } from "@/components/ads/AdsStateMessage";
import { ChoiceChip } from "@/components/ads/ChoiceChip";
import { Skeleton, SkeletonBlock } from "@/components/ui/Skeleton";
import {
  EVENT_CITIES,
  useEvent,
  useEventActions,
  useEvents,
  type EventFilter,
} from "@/controllers/use-events";
import type { EventItem } from "@/models/entities/live";
import { EventDetail, RsvpChips } from "./EventDetail";
import { EventCard, EventRow, LiveColumn } from "./live-parts";

const EVENTS_HOME = "/dashboard/events";

const CHIPS: { label: string; filter: EventFilter }[] = [
  { label: "All", filter: { kind: "all" } },
  { label: "This Week", filter: { kind: "week" } },
  ...EVENT_CITIES.map((city) => ({
    label: city,
    filter: { kind: "city", city } as EventFilter,
  })),
];

const sameFilter = (a: EventFilter, b: EventFilter) =>
  a.kind === b.kind &&
  (a.kind !== "city" || (b.kind === "city" && a.city === b.city)) &&
  (a.kind !== "fashionWeek" || (b.kind === "fashionWeek" && a.slug === b.slug));

function Chips({
  filter,
  onChange,
  disabled,
}: {
  filter: EventFilter;
  onChange: (next: EventFilter) => void;
  disabled?: boolean;
}) {
  return (
    <div
      role="group"
      aria-label="Filter events"
      className="-mt-1.5 flex gap-2 overflow-x-auto [scrollbar-width:none]"
    >
      {[
        ...(filter.kind === "fashionWeek"
          ? [{ label: "This Fashion Week", filter }]
          : []),
        ...CHIPS,
      ].map((c) => (
        <ChoiceChip
          key={c.label}
          label={c.label}
          aria-disabled={disabled || undefined}
          tabIndex={disabled ? -1 : undefined}
          className={disabled ? "pointer-events-none" : undefined}
          selected={sameFilter(filter, c.filter)}
          onClick={() => onChange(c.filter)}
        />
      ))}
    </div>
  );
}

const HOST = (
  <AdsHeaderAction href={`${EVENTS_HOME}/new`}>Host</AdsHeaderAction>
);

function ListSkeleton() {
  return (
    <div aria-hidden data-testid="events-skeleton" className="mt-4">
      <Skeleton kind="media" className="h-[189px] rounded-2xl" />
      <SkeletonBlock className="mt-4 h-2.5 w-[120px] rounded-pill" />
      <SkeletonBlock className="mt-3 h-2 w-[80px] rounded-pill" />
      {[0, 1, 2, 3].map((i) => (
        <div key={i} className="mt-5 flex items-center gap-3">
          <SkeletonBlock className="size-8 rounded-xl" />
          <div className="flex flex-1 flex-col gap-2">
            <SkeletonBlock className="h-2.5 rounded-pill" />
            <SkeletonBlock className="h-2 w-[60px] rounded-pill" />
          </div>
        </div>
      ))}
    </div>
  );
}

export function EventsScreen({
  selectedId,
  weekSlug,
}: {
  selectedId?: string;
  weekSlug?: string;
}) {
  const [filter, setFilter] = useState<EventFilter>(
    weekSlug ? { kind: "fashionWeek", slug: weekSlug } : { kind: "all" },
  );
  const list = useEvents(filter);
  const firstId =
    list.state.status === "ready" ? list.state.data[0]?.id : undefined;
  const detailId = selectedId ?? firstId ?? null;
  const detail = useEvent(detailId);

  const { patch: patchList } = list;
  const { patch: patchDetail } = detail;
  const apply = useCallback(
    (event: EventItem) => {
      patchList(event);
      patchDetail(event);
    },
    [patchList, patchDetail],
  );
  const actions = useEventActions(apply);

  const ready = list.state.status === "ready" ? list.state.data : null;
  const single = !ready || ready.length === 0;

  if (single && !selectedId) {
    return (
      <LiveColumn testId="events" state={ready ? "empty" : list.state.status}>
        <AdsHeader
          title="Events"
          backHref="/dashboard/live"
          backLabel="Back to runways"
          action={HOST}
        />
        {list.state.status === "loading" ? (
          <>
            <Chips filter={filter} onChange={setFilter} disabled />
            <ListSkeleton />
          </>
        ) : null}
        {list.state.status === "error" ? (
          <AdsStateMessage
            bodyClassName="max-w-[280px]"
            kind={list.state.offline ? "offline" : "error"}
            className="my-auto"
            title="Couldn't load events"
            body="Check your connection and try again."
            actionLabel="Try Again"
            onAction={list.reload}
          />
        ) : null}
        {ready ? (
          <AdsStateMessage
            bodyClassName="max-w-[280px]"
            kind="empty"
            icon={Calendar}
            className="my-auto"
            title="No events yet"
            body="Events from designers you follow show up here."
            actionLabel="Browse Fashion Weeks"
            actionHref="/dashboard/fashion-weeks"
          />
        ) : null}
      </LiveColumn>
    );
  }

  const [featured, ...rest] = ready ?? [];
  return (
    <div
      data-testid="events"
      data-state="ready"
      className="flex min-h-screen w-full"
    >
      <section
        aria-label="Events"
        className={clsx(
          "flex w-full flex-col px-4 min-[768px]:w-[339px] min-[768px]:shrink-0 min-[1264px]:w-[382px]",
          selectedId && "hidden md:flex",
        )}
      >
        <AdsHeader
          title="Events"
          backHref="/dashboard/live"
          backLabel="Back to runways"
          action={HOST}
        />
        <Chips filter={filter} onChange={setFilter} />
        {list.state.status === "loading" ? <ListSkeleton /> : null}
        {list.state.status === "error" ? (
          <AdsStateMessage
            bodyClassName="max-w-[280px]"
            kind={list.state.offline ? "offline" : "error"}
            className="mt-16"
            title="Couldn't load events"
            body="Check your connection and try again."
            actionLabel="Try Again"
            onAction={list.reload}
          />
        ) : null}
        {ready && single ? (
          <p className="px-2 py-16 text-center text-body text-text-2">
            No events match this filter
          </p>
        ) : null}
        {ready && !single ? (
          <>
            <div className="mt-4">
              <EventCard
                event={featured}
                href={`${EVENTS_HOME}/${featured.id}`}
                selected={featured.id === detailId}
                actions={
                  <RsvpChips
                    event={featured}
                    onRsvp={(e, next) => void actions.rsvp(e, next)}
                  />
                }
              />
            </div>
            <ul className="mt-5 flex flex-col" aria-label="Upcoming events">
              {rest.map((event) => (
                <li key={event.id}>
                  <EventRow
                    event={event}
                    href={`${EVENTS_HOME}/${event.id}`}
                    selected={event.id === detailId}
                  />
                </li>
              ))}
            </ul>
          </>
        ) : null}
      </section>
      <section
        aria-label="Event detail"
        className={clsx("min-w-0 flex-1", !selectedId && "hidden md:block")}
      >
        <EventDetail
          state={detail.state}
          onRetry={detail.reload}
          onRsvp={(e, next) => void actions.rsvp(e, next)}
          onFollow={(e, on) => void actions.follow(e, on)}
          failure={actions.failed}
        />
      </section>
    </div>
  );
}
