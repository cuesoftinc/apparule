"use client";

// My Events (R23): the host's drafts, published and past events as 3:4
// cards, with create, edit, publish and cancel within reach. Organiser and
// designer accounts aged 18 and over.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { CalendarPlus, Lock } from "@/components/icons";
import { useMemo, useState } from "react";
import { AdsHeaderAction } from "@/components/ads/AdsHeader";
import { AdsStateMessage } from "@/components/ads/AdsStateMessage";
import { Chip } from "@/components/ui/Chip";
import { PagedFooter } from "@/components/ui/PagedFooter";
import { useAuth } from "@/auth/AuthContext";
import { AppPage, PageToolbar } from "@/components/dashboard/page-scaffold";
import { hostingAccess } from "@/controllers/use-events";
import {
  myEventTab,
  useMyEvents,
  type MyEventsTab,
} from "@/controllers/use-tickets";
import type { EventItem } from "@/models/entities/live";
import { LiveState, LIVE_PHONE_COLUMN } from "./live-page";
import { TileGrid } from "./live-parts";
import {
  EventCardWithActions,
  EventCardWithActionsSkeleton,
  PillButton,
  PillLink,
  eventBadge,
} from "./organiser-parts";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

const HOME = "/dashboard/events";
const TABS: { key: MyEventsTab; label: string }[] = [
  { key: "published", label: N_("Published") },
  { key: "drafts", label: N_("Drafts") },
  { key: "past", label: N_("Past") },
];

const EMPTY: Record<MyEventsTab, { title: string; body: string }> = {
  published: {
    title: N_("Nothing published yet"),
    body: N_("Publish a draft, or host a new event."),
  },
  drafts: {
    title: N_("No drafts"),
    body: N_("Save an event as a draft and finish it later."),
  },
  past: {
    title: N_("No past events"),
    body: N_("Events that ended or were cancelled show here."),
  },
};

function EventActions({
  event,
  onPublish,
  busy,
}: {
  event: EventItem;
  onPublish: (e: EventItem) => void;
  busy: boolean;
}) {
  const t = useT();
  const tab = myEventTab(event);
  if (tab === "drafts") {
    return (
      <>
        <PillLink href={`${HOME}/${event.id}/edit`}>{t("Edit")}</PillLink>
        <PillButton
          tone="accent"
          disabled={busy}
          onClick={() => onPublish(event)}
        >
          {t("Publish")}
        </PillButton>
      </>
    );
  }
  if (tab === "published") {
    return (
      <>
        <PillLink href={`${HOME}/${event.id}/edit`}>{t("Edit")}</PillLink>
        <PillLink href={`${HOME}/${event.id}/tickets`}>{t("Tickets")}</PillLink>
      </>
    );
  }
  return <PillLink href={`${HOME}/${event.id}/tickets`}>{t("Sales")}</PillLink>;
}

export function MyEventsScreen() {
  const t = useT();
  const { account } = useAuth();
  const access = hostingAccess(account);
  const mine = useMyEvents();
  const [tab, setTab] = useState<MyEventsTab | null>(null);
  const [busy, setBusy] = useState(false);

  const rows = useMemo(
    () => (mine.state.status === "ready" ? mine.state.data : []),
    [mine.state],
  );
  const byTab = useMemo(() => {
    const out: Record<MyEventsTab, EventItem[]> = {
      drafts: [],
      published: [],
      past: [],
    };
    for (const e of rows) out[myEventTab(e)].push(e);
    out.past.reverse();
    return out;
  }, [rows]);
  const active: MyEventsTab =
    tab ??
    (byTab.published.length === 0 && byTab.drafts.length > 0
      ? "drafts"
      : "published");
  const shown = byTab[active];
  const status = mine.state.status;

  const publish = async (event: EventItem) => {
    setBusy(true);
    await mine.publish(event);
    setBusy(false);
  };

  const host = (
    <AdsHeaderAction href={`${HOME}/new`}>{t("Host")}</AdsHeaderAction>
  );

  if (access !== "allowed") {
    return (
      <AppPage className={LIVE_PHONE_COLUMN}>
        <div
          data-testid="my-events"
          data-state="denied"
          className="flex flex-1 flex-col"
        >
          <PageHeader
            title={t("My Events")}
            back={{ label: N_("Back to events"), href: HOME }}
          />
          <LiveState>
            <AdsStateMessage
              bodyClassName="max-w-[280px]"
              kind="denied"
              icon={Lock}
              title={
                access === "minor"
                  ? t("Hosting is for accounts aged 18 and over")
                  : t("Events are for organisers and designers")
              }
              body={
                access === "minor"
                  ? t("You can still go to events.")
                  : t("Turn on the Organiser role in Settings to host events.")
              }
              actionLabel={t("Browse Events")}
              actionHref={HOME}
            />
          </LiveState>
        </div>
      </AppPage>
    );
  }

  return (
    <AppPage className={LIVE_PHONE_COLUMN}>
      <div
        data-testid="my-events"
        data-state={status}
        className="flex min-h-0 flex-1 flex-col"
      >
        <PageHeader
          title={t("My Events")}
          back={{ label: N_("Back to events"), href: HOME }}
          action={host}
        />
        <PageToolbar className="max-md:px-page">
          <div
            role="group"
            aria-label={t("Show events")}
            className="-mt-1.5 flex gap-2 overflow-x-auto [scrollbar-width:none] md:mt-0"
          >
            {TABS.map((t) => (
              <Chip
                key={t.key}
                label={t.label}
                kind={active === t.key ? "selected" : "default"}
                aria-disabled={status === "loading" || undefined}
                tabIndex={status === "loading" ? -1 : undefined}
                className={
                  status === "loading" ? "pointer-events-none" : undefined
                }
                onClick={() => setTab(t.key)}
              />
            ))}
          </div>
        </PageToolbar>
        <div className="px-page pb-10 md:mt-6 md:px-0 md:pb-0">
          {status === "loading" ? (
            <div data-testid="my-events-skeleton">
              <TileGrid label={t("Loading events")}>
                {Array.from({ length: 6 }, (_, i) => (
                  <div role="listitem" key={i}>
                    <EventCardWithActionsSkeleton />
                  </div>
                ))}
              </TileGrid>
            </div>
          ) : null}
          {status === "error" ? (
            <AdsStateMessage
              bodyClassName="max-w-[280px]"
              kind={
                mine.state.status === "error" && mine.state.offline
                  ? "offline"
                  : "error"
              }
              className="mt-16"
              title={t("Couldn't load your events")}
              body={t("Check your connection and try again.")}
              actionLabel={t("Try Again")}
              onAction={mine.reload}
            />
          ) : null}
          {status === "ready" && shown.length === 0 ? (
            <AdsStateMessage
              bodyClassName="max-w-[280px]"
              kind="empty"
              icon={CalendarPlus}
              className="mt-16"
              title={EMPTY[active].title}
              body={EMPTY[active].body}
              actionLabel={t("Host an Event")}
              actionHref={`${HOME}/new`}
            />
          ) : null}
          {status === "ready" && shown.length > 0 ? (
            <TileGrid
              label={t("{tab} events", {
                tab: t(TABS.find((tab) => tab.key === active)?.label ?? ""),
              })}
            >
              {shown.map((event) => (
                <div role="listitem" key={event.id}>
                  <EventCardWithActions
                    event={event}
                    badge={eventBadge(event)}
                    actions={
                      <EventActions
                        event={event}
                        onPublish={(e) => void publish(e)}
                        busy={busy}
                      />
                    }
                  />
                </div>
              ))}
            </TileGrid>
          ) : null}
          {status === "ready" ? (
            <PagedFooter
              hasMore={mine.more.hasMore}
              loading={mine.more.loadingMore}
              failed={mine.more.loadMoreFailed}
              onLoadMore={mine.more.loadMore}
              count={rows.length}
              skeleton={
                <TileGrid label={t("Loading")}>
                  <EventCardWithActionsSkeleton />
                  <EventCardWithActionsSkeleton />
                </TileGrid>
              }
              testId="my-events-footer"
            />
          ) : null}
          {mine.failure ? (
            <p role="alert" className="mt-4 text-caption text-error">
              {mine.failure}
            </p>
          ) : null}
        </div>
      </div>
    </AppPage>
  );
}
