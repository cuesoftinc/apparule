"use client";

// My Tickets (R23): every ticket the viewer bought, a 3:4 card each with its
// code.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { Ticket } from "@/components/icons";
import clsx from "clsx";
import { AdsStateMessage } from "@/components/ads/AdsStateMessage";
import { AppPage } from "@/components/dashboard/page-scaffold";
import { useToasts } from "@/components/dashboard/toast-context";
import { PagedFooter } from "@/components/ui/PagedFooter";
import { SkeletonBlock } from "@/components/ui/Skeleton";
import { TILE_ASPECT } from "@/components/ui/tile-shape";
import { useMyTickets } from "@/controllers/use-tickets";
import { copyText } from "@/lib/copy-text";
import { formatDayYear } from "./live-format";
import { LIVE_PHONE_COLUMN } from "./live-page";
import { TileGrid } from "./live-parts";
import { EventTile, PillButton } from "./organiser-parts";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

const HOME = "/dashboard/events";

/** One ticket while it loads: the tile's shape, the code line and the Copy pill. */
function TicketSkeleton() {
  return (
    <div aria-hidden data-testid="ticket-skeleton" className="min-w-0">
      <SkeletonBlock className={clsx(TILE_ASPECT, "w-full rounded-2xl")} />
      <div className="mt-2 flex h-8 items-center justify-between gap-2 px-0.5">
        <SkeletonBlock className="h-3 w-24 rounded-pill" />
        <SkeletonBlock className="h-8 w-16 rounded-pill" />
      </div>
    </div>
  );
}

export function MyTicketsScreen() {
  const t = useT();
  const tickets = useMyTickets();
  const { showToast } = useToasts();
  const status = tickets.state.status;
  const rows = status === "ready" ? tickets.state.data : [];

  return (
    <AppPage className={LIVE_PHONE_COLUMN}>
      <div
        data-testid="my-tickets"
        data-state={status}
        className="flex min-h-0 flex-1 flex-col"
      >
        <PageHeader
          title={t("My Tickets")}
          back={{ label: N_("Back to events"), href: HOME }}
        />
        <div className="px-page pb-10 md:mt-2 md:px-0 md:pb-0">
          {status === "loading" ? (
            <div data-testid="tickets-skeleton">
              <TileGrid label={t("Loading tickets")}>
                {Array.from({ length: 4 }, (_, i) => (
                  <div role="listitem" key={i}>
                    <TicketSkeleton />
                  </div>
                ))}
              </TileGrid>
            </div>
          ) : null}
          {status === "error" || status === "denied" ? (
            <AdsStateMessage
              bodyClassName="max-w-[280px]"
              kind={
                tickets.state.status === "error" && tickets.state.offline
                  ? "offline"
                  : "error"
              }
              className="mt-16"
              title={t("Couldn't load your tickets")}
              body={t("Check your connection and try again.")}
              actionLabel={t("Try Again")}
              onAction={tickets.reload}
            />
          ) : null}
          {status === "ready" && rows.length === 0 ? (
            <AdsStateMessage
              bodyClassName="max-w-[280px]"
              kind="empty"
              icon={Ticket}
              className="mt-16"
              title={t("No tickets yet")}
              body={t(
                "Tickets you buy for an event show here with their codes.",
              )}
              actionLabel={t("Browse Events")}
              actionHref={HOME}
            />
          ) : null}
          {rows.length > 0 ? (
            <TileGrid label={t("Tickets")}>
              {rows.map(({ ticket, event }) => (
                <div role="listitem" key={ticket.id}>
                  <article data-testid="my-ticket" className="min-w-0">
                    <EventTile
                      event={event}
                      line={formatDayYear(event.starts_at, event.timezone)}
                      href={`${HOME}/${event.id}`}
                    />
                    <div className="mt-2 flex h-8 items-center justify-between gap-2 px-0.5">
                      <span
                        data-testid="ticket-code"
                        className="tnum truncate font-mono text-body font-semibold tracking-wide text-text"
                      >
                        {ticket.code}
                      </span>
                      <PillButton
                        aria-label={t("Copy code {code}", {
                          code: ticket.code,
                        })}
                        onClick={() => {
                          void copyText(ticket.code);
                          showToast({
                            kind: "success",
                            message: N_("Code copied"),
                          });
                        }}
                      >
                        {t("Copy")}
                      </PillButton>
                    </div>
                  </article>
                </div>
              ))}
            </TileGrid>
          ) : null}
          {status === "ready" ? (
            <PagedFooter
              hasMore={tickets.more.hasMore}
              loading={tickets.more.loadingMore}
              failed={tickets.more.loadMoreFailed}
              onLoadMore={tickets.more.loadMore}
              count={rows.length}
              skeleton={
                <TileGrid label={t("Loading")}>
                  <TicketSkeleton />
                  <TicketSkeleton />
                </TileGrid>
              }
              testId="tickets-footer"
            />
          ) : null}
        </div>
      </div>
    </AppPage>
  );
}
