"use client";

// Events (LV11 with LV6, pages.md D-7 `/app/events`): the list on the left,
// the chosen event on the right. On the desktop scaffold the two sit side by
// side from 880 (the split-page threshold), loading included; under it one
// shows at a time, the event on its own route with its own title row. A list
// that is empty or failed takes the whole body, its state centred in the
// space left. Under 744 the phone layout is kept as drawn.
import clsx from "clsx";
import { Calendar } from "@/components/icons";
import { useCallback, useState } from "react";
import { useAuth } from "@/auth/AuthContext";
import { AdsHeaderAction } from "@/components/ads/AdsHeader";
import { AdsStateMessage } from "@/components/ads/AdsStateMessage";
import { AppPage, PageToolbar } from "@/components/dashboard/page-scaffold";
import { Chip } from "@/components/ui/Chip";
import { PagedFooter } from "@/components/ui/PagedFooter";
import { SkeletonBlock } from "@/components/ui/Skeleton";
import {
  EVENT_CITIES,
  hostingAccess,
  useEvent,
  useEventActions,
  useEvents,
  type EventFilter,
} from "@/controllers/use-events";
import type { EventItem } from "@/models/entities/live";
import { EventDetail, EventDetailSkeleton, RsvpChips } from "./EventDetail";
import { EventCard, EventCardSkeleton, EventRow } from "./live-parts";
import { PillLink } from "./organiser-parts";
import {
  ItemTitleRow,
  LIVE_PHONE_COLUMN,
  LivePageHeader,
  LiveState,
  SPLIT_LIST,
} from "./live-page";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

const EVENTS_HOME = "/dashboard/events";

const CHIPS: { label: string; filter: EventFilter }[] = [
  { label: N_("All"), filter: { kind: "all" } },
  { label: N_("This Week"), filter: { kind: "week" } },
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
  const t = useT();
  return (
    <div
      role="group"
      aria-label={t("Filter events")}
      className="mt-2 flex gap-2 overflow-x-auto [scrollbar-width:none] md:mt-0"
    >
      {[
        ...(filter.kind === "fashionWeek"
          ? [{ label: N_("This Fashion Week"), filter }]
          : []),
        ...CHIPS,
      ].map((c) => (
        <Chip
          key={c.label}
          label={c.label}
          aria-disabled={disabled || undefined}
          tabIndex={disabled ? -1 : undefined}
          className={disabled ? "pointer-events-none" : undefined}
          kind={sameFilter(filter, c.filter) ? "selected" : "default"}
          onClick={() => onChange(c.filter)}
        />
      ))}
    </div>
  );
}

/** Where an account's own events, tickets and invites live. */
function YourEvents({ host, designer }: { host: boolean; designer: boolean }) {
  const t = useT();
  return (
    <nav
      aria-label={t("Your events")}
      data-testid="your-events"
      className="mt-3 flex gap-2 overflow-x-auto px-page [scrollbar-width:none] md:px-0"
    >
      {host ? (
        <PillLink href={`${EVENTS_HOME}/mine`}>{t("My Events")}</PillLink>
      ) : null}
      <PillLink href="/dashboard/tickets">{t("My Tickets")}</PillLink>
      {designer ? (
        <PillLink href={`${EVENTS_HOME}/invites`}>{t("Invites")}</PillLink>
      ) : null}
    </nav>
  );
}

function HostAction() {
  const t = useT();
  return (
    <AdsHeaderAction href={`${EVENTS_HOME}/new`}>{t("Host")}</AdsHeaderAction>
  );
}

function EventRowSkeleton() {
  return (
    <div
      data-testid="event-row-skeleton"
      className="flex items-center gap-3 px-1 py-2 md:-mx-1"
    >
      <span className="flex w-11 shrink-0 flex-col items-center gap-1.5">
        <SkeletonBlock className="h-2 w-6 rounded-pill" />
        <SkeletonBlock className="h-5 w-7 rounded-md" />
      </span>
      <span className="flex min-w-0 flex-1 flex-col">
        <span className="flex h-5 items-center">
          <SkeletonBlock className="h-2.5 w-[70%] rounded-pill" />
        </span>
        <span className="flex h-[18px] items-center">
          <SkeletonBlock className="h-2 w-[55%] rounded-pill" />
        </span>
        <span className="flex h-[18px] items-center">
          <SkeletonBlock className="h-2 w-[60px] rounded-pill" />
        </span>
      </span>
      <SkeletonBlock className="size-14 shrink-0 rounded-xl" />
    </div>
  );
}

function EventsListSkeleton() {
  // Mirrors the loaded list box for box: the next event's card (cover, the
  // title and line, the going count with the Interested and Going chips),
  // then the rows at their 72 px pitch (Date Block, three lines, the 56 px
  // cover on the right), two across from 744 to 879, where the list has the
  // width to itself. Lock: e2e/split-pages.spec.ts.
  return (
    <div aria-hidden data-testid="events-skeleton" className="mt-4 md:mt-0">
      <EventCardSkeleton />
      <div className="mt-5 flex flex-col md:grid md:grid-cols-2 md:gap-x-6 min-[880px]:flex">
        {[0, 1, 2, 3].map((i) => (
          <EventRowSkeleton key={i} />
        ))}
      </div>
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
  const t = useT();
  const { account } = useAuth();
  const canHost = hostingAccess(account) === "allowed";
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

  const status = list.state.status;
  const ready = status === "ready" ? list.state.data : null;
  const none = ready !== null && ready.length === 0;
  // The page is one state (no list, no pane) when the list failed or came
  // back empty and no event is in the address; loading draws the split.
  const listless = !selectedId && (status === "error" || none);
  const filtered = filter.kind !== "all";
  // The chips show with the list and while it loads (off), and with an
  // empty filtered list so another can be picked; a failed or empty
  // unfiltered list drops them, as Runways and Fashion Weeks do.
  const chips = status === "loading" || (ready !== null && (!none || filtered));

  const [featured, ...rest] = ready ?? [];
  return (
    <AppPage
      fill={!listless}
      className={listless ? LIVE_PHONE_COLUMN : undefined}
    >
      <div
        data-testid="events"
        data-state={ready ? (none ? "empty" : "ready") : status}
        className="flex min-h-0 flex-1 flex-col"
      >
        {/* On an event's own route under 880 the event is the page. */}
        <div
          className={clsx(
            "flex shrink-0 flex-col",
            selectedId && "hidden min-[880px]:flex",
          )}
        >
          <LivePageHeader
            title={t("Events")}
            back={{ label: N_("Back to runways"), href: "/dashboard/live" }}
            action={<HostAction />}
          />
          <YourEvents
            host={canHost}
            designer={account?.designer.enabled === true}
          />
          {chips ? (
            <PageToolbar className="max-md:px-page">
              <Chips
                filter={filter}
                onChange={setFilter}
                disabled={status === "loading"}
              />
            </PageToolbar>
          ) : null}
        </div>
        {listless && status === "error" ? (
          <LiveState>
            <AdsStateMessage
              bodyClassName="max-w-[280px]"
              kind={list.state.offline ? "offline" : "error"}
              title={t("Couldn't load events")}
              body={t("Check your connection and try again.")}
              actionLabel={t("Try Again")}
              onAction={list.reload}
            />
          </LiveState>
        ) : null}
        {listless && none && filtered ? (
          <LiveState>
            <AdsStateMessage
              bodyClassName="max-w-[280px]"
              kind="empty"
              icon={Calendar}
              title={t("No events match this filter")}
              body={t("Try another city or week.")}
              actionLabel={t("Show All Events")}
              onAction={() => setFilter({ kind: "all" })}
            />
          </LiveState>
        ) : null}
        {listless && none && !filtered ? (
          <LiveState>
            <AdsStateMessage
              bodyClassName="max-w-[280px]"
              kind="empty"
              icon={Calendar}
              title={t("No events yet")}
              body={t("Events from designers you follow show up here.")}
              actionLabel={t("Browse Fashion Weeks")}
              actionHref="/dashboard/fashion-weeks"
            />
          </LiveState>
        ) : null}
        {listless ? null : (
          <div
            data-testid="events-split"
            className={clsx(
              "flex min-h-0 w-full flex-1 min-[880px]:gap-8",
              // on an item's own route under 880 the header is hidden
              selectedId ? "min-[880px]:mt-6" : "md:mt-6",
            )}
          >
            <section
              aria-label={t("Events")}
              data-testid="events-list-pane"
              className={clsx(
                "w-full px-page md:px-0",
                SPLIT_LIST,
                selectedId && "hidden min-[880px]:block",
              )}
            >
              {status === "loading" ? <EventsListSkeleton /> : null}
              {status === "error" ? (
                <AdsStateMessage
                  bodyClassName="max-w-[280px]"
                  kind={list.state.offline ? "offline" : "error"}
                  className="mt-16"
                  title={t("Couldn't load events")}
                  body={t("Check your connection and try again.")}
                  actionLabel={t("Try Again")}
                  onAction={list.reload}
                />
              ) : null}
              {none ? (
                <p className="px-2 py-16 text-center text-body text-text-2">
                  {t("No events match this filter")}
                </p>
              ) : null}
              {ready && !none ? (
                <>
                  <div className="mt-4 md:mt-0">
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
                  {/* Two rows across while the list has the width to itself,
                      and only with two or more: one row keeps the width. */}
                  <ul
                    className={clsx(
                      "mt-5 flex flex-col",
                      rest.length > 1 &&
                        "md:grid md:grid-cols-2 md:gap-x-6 min-[880px]:flex",
                    )}
                    aria-label={t("Upcoming events")}
                  >
                    {rest.map((event) => (
                      <li key={event.id} className="min-w-0">
                        <EventRow
                          event={event}
                          href={`${EVENTS_HOME}/${event.id}`}
                          selected={event.id === detailId}
                        />
                      </li>
                    ))}
                  </ul>
                  <PagedFooter
                    hasMore={list.more.hasMore}
                    loading={list.more.loadingMore}
                    failed={list.more.loadMoreFailed}
                    onLoadMore={list.more.loadMore}
                    count={ready.length}
                    skeleton={
                      <div className="flex flex-col md:grid md:grid-cols-2 md:gap-x-6 min-[880px]:flex">
                        <EventRowSkeleton />
                        <EventRowSkeleton />
                      </div>
                    }
                    testId="events-footer"
                  />
                </>
              ) : null}
            </section>
            <section
              aria-label={t("Event detail")}
              data-testid="event-pane"
              className={clsx(
                "min-w-0 flex-1 min-[880px]:overflow-y-auto",
                selectedId
                  ? "flex flex-col"
                  : "hidden min-[880px]:flex min-[880px]:flex-col",
              )}
            >
              {selectedId ? (
                <ItemTitleRow
                  title={t("Event")}
                  back={{ label: N_("Back to events"), href: EVENTS_HOME }}
                  phone="hidden"
                />
              ) : null}
              {status === "loading" && !selectedId ? (
                <EventDetailSkeleton />
              ) : (
                <EventDetail
                  state={detail.state}
                  onRetry={detail.reload}
                  onRsvp={(e, next) => void actions.rsvp(e, next)}
                  onFollow={(e, on) => void actions.follow(e, on)}
                  onChange={apply}
                  failure={actions.failed}
                />
              )}
            </section>
          </div>
        )}
      </div>
    </AppPage>
  );
}
