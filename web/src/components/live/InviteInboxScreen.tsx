"use client";

// Event invites (R23): the invited designer's inbox with Accept and Decline.
// An accepted designer joins the event's line-up.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { Lock, MailOpen } from "@/components/icons";
import { AdsStateMessage } from "@/components/ads/AdsStateMessage";
import { AppPage } from "@/components/dashboard/page-scaffold";
import { useAuth } from "@/auth/AuthContext";
import { SkeletonBlock } from "@/components/ui/Skeleton";
import { TILE_ASPECT } from "@/components/ui/tile-shape";
import { useMyInvites } from "@/controllers/use-invites";
import { formatDayYear } from "./live-format";
import { LIVE_PHONE_COLUMN, LiveState } from "./live-page";
import { TileGrid } from "./live-parts";
import { EventTile, PillButton } from "./organiser-parts";
import clsx from "clsx";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

const HOME = "/dashboard/events";

/** One invite while it loads: the tile's shape, two text lines and the two pills. */
function InviteSkeleton() {
  return (
    <div aria-hidden data-testid="invite-skeleton" className="min-w-0">
      <SkeletonBlock className={clsx(TILE_ASPECT, "w-full rounded-2xl")} />
      <div className="mt-2 flex h-10 flex-col justify-center gap-1.5 px-0.5">
        <SkeletonBlock className="h-2.5 w-3/4 rounded-pill" />
        <SkeletonBlock className="h-2 w-1/2 rounded-pill" />
      </div>
      <div className="mt-1 flex h-8 items-center gap-2 px-0.5">
        <SkeletonBlock className="h-8 w-[72px] rounded-pill" />
        <SkeletonBlock className="h-8 w-[72px] rounded-pill" />
      </div>
    </div>
  );
}

export function InviteInboxScreen() {
  const t = useT();
  const { account } = useAuth();
  const invites = useMyInvites();
  const status = invites.state.status;
  const rows = status === "ready" ? invites.state.data : [];

  if (!account?.designer.enabled) {
    return (
      <AppPage className={LIVE_PHONE_COLUMN}>
        <div
          data-testid="invite-inbox"
          data-state="denied"
          className="flex flex-1 flex-col"
        >
          <PageHeader
            title={t("Event Invites")}
            back={{ label: N_("Back to events"), href: HOME }}
          />
          <LiveState>
            <AdsStateMessage
              bodyClassName="max-w-[280px]"
              kind="denied"
              icon={Lock}
              title={t("Invites are for designers")}
              body={t("Hosts invite designers to show at their events.")}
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
        data-testid="invite-inbox"
        data-state={status}
        className="flex min-h-0 flex-1 flex-col"
      >
        <PageHeader
          title={t("Event Invites")}
          back={{ label: N_("Back to events"), href: HOME }}
        />
        <div className="px-page pb-10 md:mt-2 md:px-0 md:pb-0">
          {status === "loading" ? (
            <div data-testid="invites-skeleton">
              <TileGrid label={t("Loading invites")}>
                {Array.from({ length: 4 }, (_, i) => (
                  <div role="listitem" key={i}>
                    <InviteSkeleton />
                  </div>
                ))}
              </TileGrid>
            </div>
          ) : null}
          {status === "error" ? (
            <AdsStateMessage
              bodyClassName="max-w-[280px]"
              kind={
                invites.state.status === "error" && invites.state.offline
                  ? "offline"
                  : "error"
              }
              className="mt-16"
              title={t("Couldn't load your invites")}
              body={t("Check your connection and try again.")}
              actionLabel={t("Try Again")}
              onAction={invites.reload}
            />
          ) : null}
          {status === "ready" && rows.length === 0 ? (
            <AdsStateMessage
              bodyClassName="max-w-[280px]"
              kind="empty"
              icon={MailOpen}
              className="mt-16"
              title={t("No invites waiting")}
              body={t(
                "When a host invites you to show at an event, it appears here.",
              )}
              actionLabel={t("Browse Events")}
              actionHref={HOME}
            />
          ) : null}
          {rows.length > 0 ? (
            <TileGrid label={t("Event invites")}>
              {rows.map((invite) => (
                <div role="listitem" key={invite.id}>
                  <article data-testid="invite" className="min-w-0">
                    <EventTile
                      event={invite.event}
                      line={[
                        invite.event.host?.display_name,
                        formatDayYear(
                          invite.event.starts_at,
                          invite.event.timezone,
                        ),
                      ]
                        .filter(Boolean)
                        .join(" · ")}
                      href={`${HOME}/${invite.event.id}`}
                    />
                    <p
                      data-testid="invite-message"
                      className="mt-2 line-clamp-2 h-10 px-0.5 text-caption text-text-2"
                    >
                      {invite.message || t("No message.")}
                    </p>
                    <div className="mt-1 flex h-8 items-center gap-2 px-0.5">
                      <PillButton
                        tone="accent"
                        disabled={invites.busy === invite.id}
                        onClick={() => void invites.accept(invite.id)}
                      >
                        {t("Accept")}
                      </PillButton>
                      <PillButton
                        disabled={invites.busy === invite.id}
                        onClick={() => void invites.decline(invite.id)}
                      >
                        {t("Decline")}
                      </PillButton>
                    </div>
                  </article>
                </div>
              ))}
            </TileGrid>
          ) : null}
          {invites.failure ? (
            <p role="alert" className="mt-4 text-caption text-error">
              {invites.failure}
            </p>
          ) : null}
        </div>
      </div>
    </AppPage>
  );
}
