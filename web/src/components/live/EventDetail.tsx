"use client";

// Event (LV6): the detail pane. Variants: Live (Watch Live), Ended (Watch
// Replay), Cancelled (the banner); Loading, Error and No Access draw their own
// frames. The primary action sits at the foot of the pane, held on the pane's
// bottom edge from 880 while the pane scrolls. Under 744 the phone draws its
// back arrow on the cover (or a centred header over a state); from 744 the
// event's own route has the page's title row instead (live-page ItemTitleRow).
import { ButtonLink } from "@/components/ui/Button";
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import Image from "next/image";
import Link from "next/link";
import { useRouter } from "next/navigation";
import {
  Bell,
  Calendar,
  CalendarDays,
  ChevronLeft,
  ChevronRight,
  CircleAlert,
  Ellipsis,
  MapPin,
  Users,
} from "@/components/icons";
import { useState, type ReactNode } from "react";
import { AdsStateMessage } from "@/components/ads/AdsStateMessage";
import { Chip } from "@/components/ui/Chip";
import { Avatar } from "@/components/ui/Avatar";
import { Button } from "@/components/ui/Button";
import { SkeletonBlock } from "@/components/ui/Skeleton";
import { TILE_ASPECT } from "@/components/ui/tile-shape";
import { ReportDialog } from "@/components/dashboard/safety/ReportDialog";
import { useToasts } from "@/components/dashboard/toast-context";
import type { Load } from "@/controllers/use-live";
import { hasRole, useRoles } from "@/controllers/use-roles";
import { usePressKit } from "@/controllers/use-trade";
import { formatCount } from "@/lib/format";
import type { EventItem, RsvpState } from "@/models/entities/live";
import { downloadEventIcs } from "./event-calendar";
import {
  eventPhase,
  eventPlace,
  formatClockExact,
  formatDayYear,
  type EventPhase,
} from "./live-format";
import { HostTools, InviteNotice, LineUp, TicketPanel } from "./EventExtras";
import { DateBlock } from "./live-parts";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { tNow } from "@/i18n/marker";

const EVENTS_HOME = "/dashboard/events";

/** The pane fills the screen on a phone, the room under the title row from 744 and the split pane's height from 880. */
const PANE =
  "flex min-h-screen flex-col md:min-h-0 md:flex-1 min-[880px]:shrink-0 min-[880px]:grow";

/** The event's cover: the tile shape, a sheet top on a phone, from 744 the pane's width, under half the screen tall so the title and answer chips show in the first screen. */
const COVER = `${TILE_ASPECT} rounded-t-3xl md:max-h-[min(560px,45vh)] md:rounded-2xl`;

const FOOT =
  "inline-flex h-[52px] w-full cursor-pointer items-center justify-center rounded-card text-body font-bold transition-[color,background-color,border-color,transform] duration-120 ease-standard motion-reduce:transition-none";

/** Interested and Going: one tap answers, a second tap clears. */
export function RsvpChips({
  event,
  onRsvp,
}: {
  event: EventItem;
  onRsvp: (event: EventItem, next: RsvpState) => void;
}) {
  const t = useT();
  const mine = event.my_rsvp?.state;
  return (
    <div role="group" aria-label={t("Your answer")} className="flex gap-2">
      <Chip
        label={t("Interested")}
        kind={mine === "interested" ? "selected" : "default"}
        onClick={() => onRsvp(event, "interested")}
      />
      <Chip
        label={t("Going")}
        kind={mine === "going" ? "selected" : "default"}
        onClick={() => onRsvp(event, "going")}
      />
    </div>
  );
}

function InfoRow({ icon, children }: { icon: ReactNode; children: ReactNode }) {
  return (
    <p className="tnum flex items-center gap-3 text-body text-text-2">
      <span className="shrink-0">{icon}</span>
      <span className="min-w-0">{children}</span>
    </p>
  );
}

function Banner({
  tone,
  title,
  body,
}: {
  tone: "accent" | "error";
  title: string;
  body: string;
}) {
  return (
    <div
      role="status"
      data-testid="event-banner"
      className="mt-5 flex items-center gap-3 border-b border-border px-3 pb-3"
    >
      {tone === "error" ? (
        <CircleAlert size={22} className="shrink-0 text-error" aria-hidden />
      ) : (
        <Bell size={22} className="shrink-0 text-accent" aria-hidden />
      )}
      <div className="min-w-0">
        <p className="text-body font-semibold text-text">{title}</p>
        <p className="text-caption text-text-2">{body}</p>
      </div>
    </div>
  );
}

function PaneHeader({ title }: { title: string }) {
  const t = useT();
  return (
    <header className="grid h-[76px] grid-cols-[1fr_auto_1fr] items-center px-page pt-4 md:hidden">
      <Link
        href={EVENTS_HOME}
        aria-label={t("Back to events")}
        className="grid size-10 cursor-pointer place-items-center rounded-pill text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
      >
        <ChevronLeft size={24} aria-hidden />
      </Link>
      <h2 className="text-body-lg font-bold text-text">{title}</h2>
      <span />
    </header>
  );
}

/** The host always reaches the kit; everyone else only once the host has published it. */
function PressKitLink({ event }: { event: EventItem }) {
  const t = useT();
  const { kit } = usePressKit({ kind: "event", id: event.id });
  if (!event.is_host && kit?.published !== true) return null;
  return (
    <ButtonLink
      kind="secondary"
      size="sm"
      href={`${EVENTS_HOME}/${event.id}/press-kit`}
      className="self-start"
    >
      {t("pressKitTitle")}
    </ButtonLink>
  );
}

export function EventDetailSkeleton() {
  const t = useT();
  return (
    <div data-testid="event-skeleton" className={PANE}>
      <SkeletonBlock className={clsx(COVER, "w-full shrink-0")} />
      <div className="flex flex-1 flex-col px-page pt-5 md:px-0 md:pt-6">
        <div className="flex h-[54px] flex-col justify-center gap-2">
          <SkeletonBlock className="h-4 w-[180px] rounded-pill" />
          <SkeletonBlock className="h-3 w-[120px] rounded-pill" />
        </div>
        <div className="mt-4 flex flex-col gap-3">
          {[0, 1, 2].map((i) => (
            <span key={i} className="flex h-5 items-center gap-2">
              <SkeletonBlock className="size-4 shrink-0 rounded-md" />
              <SkeletonBlock className="h-2.5 w-[170px] rounded-pill" />
            </span>
          ))}
        </div>
        <div className="mt-4 flex gap-2">
          <SkeletonBlock className="h-8 w-[88px] rounded-pill" />
          <SkeletonBlock className="h-8 w-[64px] rounded-pill" />
        </div>
        <span className="mt-8 flex h-5 items-center">
          <SkeletonBlock className="h-3 w-14 rounded-pill" />
        </span>
        <SkeletonBlock className="mt-4 h-2.5 rounded-pill" />
        <SkeletonBlock className="mt-3 h-2.5 w-3/4 rounded-pill" />
        <div className="mt-6 md:mb-6 md:mt-auto min-[880px]:mb-0">
          <Button kind="secondary" className="w-full" disabled>
            {t("Add to Calendar")}
          </Button>
        </div>
      </div>
    </div>
  );
}

function infoLines(event: EventItem, phase: EventPhase) {
  const day = formatDayYear(event.starts_at, event.timezone);
  const when =
    phase === "live"
      ? tNow("Live now · Started {time}", {
          time: formatClockExact(
            event.live?.started_at ?? event.starts_at,
            event.timezone,
          ),
        })
      : phase === "ended"
        ? tNow("{date} · Ended {time}", {
            date: day,
            time: formatClockExact(event.ends_at, event.timezone),
          })
        : `${day} · ${formatClockExact(event.starts_at, event.timezone)}`;
  const people =
    phase === "live"
      ? tNow("{count} going · {count2} watching", {
          count: formatCount(event.going_count),
          count2: formatCount(event.live?.viewers ?? 0),
        })
      : phase === "ended"
        ? tNow("{count} went", { count: formatCount(event.going_count) })
        : phase === "cancelled"
          ? tNow("{count} had said going", {
              count: formatCount(event.going_count),
            })
          : tNow("{going} going · {interested} interested", {
              going: formatCount(event.going_count),
              interested: formatCount(event.interested_count),
            });
  return { when, people };
}

function EventBody({
  event,
  onRsvp,
  onFollow,
  onChange,
  failure,
}: {
  event: EventItem;
  onRsvp: (event: EventItem, next: RsvpState) => void;
  onFollow: (event: EventItem, on: boolean) => void;
  onChange?: (event: EventItem) => void;
  failure: string | null;
}) {
  const t = useT();
  const { showToast } = useToasts();
  const router = useRouter();
  const [reporting, setReporting] = useState(false);
  const pressRole = hasRole(useRoles().roles, "press");
  const phase = eventPhase(event);
  const { when, people } = infoLines(event, phase);
  const city = event.venue?.city ?? tNow("Online");
  return (
    <article data-testid="event-detail" data-phase={phase} className={PANE}>
      <div
        className={clsx(
          COVER,
          "relative w-full shrink-0 overflow-hidden bg-raised",
        )}
      >
        {event.cover_url ? (
          <Image
            src={event.cover_url}
            alt=""
            fill
            priority
            sizes="(max-width: 743px) 100vw, 820px"
            className="object-cover object-[50%_25%]"
          />
        ) : null}
        <div
          aria-hidden
          className="absolute inset-x-0 top-0 h-20 bg-gradient-to-b from-scrim/40 to-transparent md:hidden"
        />
        <Link
          href={EVENTS_HOME}
          aria-label={t("Back to events")}
          className="absolute start-3 top-4 grid size-10 cursor-pointer place-items-center rounded-pill text-on-media md:hidden transition-colors duration-120 ease-standard hover:bg-scrim/30 active:bg-scrim/50 motion-reduce:transition-none"
        >
          <ChevronLeft size={24} aria-hidden />
        </Link>
        {event.is_host ? null : (
          <Pressable
            type="button"
            aria-label={t("More")}
            onClick={() => setReporting(true)}
            className="absolute end-3 top-4 grid size-10 cursor-pointer place-items-center rounded-pill text-on-media transition-colors duration-120 ease-standard hover:bg-scrim/30 active:bg-scrim/50 motion-reduce:transition-none"
          >
            <Ellipsis size={24} aria-hidden />
          </Pressable>
        )}
      </div>
      {reporting ? (
        <ReportDialog
          open
          onOpenChange={setReporting}
          subject={{ kind: "event", id: event.id }}
          blockTarget={
            event.host
              ? {
                  username: event.host.username,
                  name: event.host.display_name,
                  avatarUrl: event.host.avatar_url,
                }
              : null
          }
          // A blocked host's event reads as unavailable, so the page leaves.
          onBlocked={() => router.push(EVENTS_HOME)}
        />
      ) : null}
      <div className="flex flex-1 flex-col px-page pt-5 md:px-0 md:pt-6">
        <div className="flex items-center gap-4">
          <DateBlock
            iso={event.starts_at}
            timeZone={event.timezone}
            className="w-11 min-[880px]:hidden"
          />
          <div className="min-w-0">
            <h2 className="font-display text-title-lg font-bold leading-8 text-text">
              {event.title}
            </h2>
            {event.host ? (
              <p className="text-body-lg text-text-2">
                {t("Hosted by")} {event.host.display_name}
              </p>
            ) : null}
          </div>
        </div>
        <div className="mt-4 flex flex-col gap-3">
          <InfoRow icon={<CalendarDays size={18} aria-hidden />}>
            {when}
          </InfoRow>
          <InfoRow icon={<MapPin size={18} aria-hidden />}>
            {eventPlace(event)}
          </InfoRow>
          {event.can_see_guest_list && !event.is_host ? (
            <Link
              href={`${EVENTS_HOME}/${event.id}/attendees`}
              data-testid="event-guest-list-link"
              className="tnum -mx-2 flex cursor-pointer items-center gap-3 rounded-card px-2 py-1 text-body text-text-2 transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed focus-visible:ring-2 focus-visible:ring-accent motion-reduce:transition-none"
            >
              <span className="shrink-0">
                <Users size={18} aria-hidden />
              </span>
              <span className="min-w-0 flex-1">{people}</span>
              <span className="shrink-0 font-semibold text-text">
                {t("Guest List")}
              </span>
              <ChevronRight
                size={18}
                className="shrink-0 text-text-2"
                aria-hidden
              />
            </Link>
          ) : (
            <InfoRow icon={<Users size={18} aria-hidden />}>{people}</InfoRow>
          )}
        </div>
        {phase === "upcoming" ? (
          <div className="mt-4">
            <RsvpChips event={event} onRsvp={onRsvp} />
            {failure ? (
              <p role="alert" className="mt-2 text-caption text-error">
                {failure}
              </p>
            ) : null}
          </div>
        ) : null}
        <InviteNotice event={event} />
        {phase === "live" ? (
          <Banner
            tone="accent"
            title={t("Live now")}
            body={t("{count} people are watching the runway show.", {
              count: formatCount(event.live?.viewers ?? 0),
            })}
          />
        ) : null}
        {phase === "ended" ? (
          <Banner
            tone="accent"
            title={t("This event has ended")}
            body={t("Watch the replay or see who went.")}
          />
        ) : null}
        {phase === "cancelled" ? (
          <Banner
            tone="error"
            title={t("This event was cancelled")}
            body={
              event.host
                ? t("{host} cancelled it. Everyone who said Going was told.", {
                    host: event.host.display_name,
                  })
                : t("Everyone who said Going is told it was cancelled.")
            }
          />
        ) : null}
        <h2 className="mt-8 text-body font-semibold text-text">{t("About")}</h2>
        <p className="mt-4 text-body-lg text-text">{event.description}</p>
        <LineUp event={event} />
        {event.ticketing &&
        event.status === "published" &&
        (phase === "upcoming" || phase === "live") ? (
          <TicketPanel key={event.id} event={event} />
        ) : null}
        {event.is_host ? <HostTools event={event} onChange={onChange} /> : null}
        <div className="mt-4 flex flex-wrap gap-2">
          <PressKitLink event={event} />
          {event.is_host || pressRole ? (
            <ButtonLink
              kind="secondary"
              size="sm"
              href={`${EVENTS_HOME}/${event.id}/press`}
              className="self-start"
            >
              {t("pressAccreditationsTitle")}
            </ButtonLink>
          ) : null}
        </div>
        {event.host || event.is_host ? (
          <div className="mt-4 flex items-center gap-3">
            {event.host ? (
              <>
                <Avatar
                  size={44}
                  name={event.host.display_name}
                  src={event.host.avatar_url}
                />
                <div className="min-w-0 flex-1">
                  <p className="truncate font-display text-body font-bold text-text">
                    {event.host.display_name}
                  </p>
                  <p className="text-caption text-text-2">
                    {t("Host ·")} {city}
                  </p>
                </div>
              </>
            ) : (
              <span className="flex-1" />
            )}
            {event.is_host ? (
              <ButtonLink
                kind="secondary"
                size="sm"
                href={`${EVENTS_HOME}/${event.id}/attendees`}
              >
                {t("Guest List")}
              </ButtonLink>
            ) : (
              <Button
                kind="secondary"
                size="sm"
                aria-pressed={event.host_followed}
                onClick={() => onFollow(event, !event.host_followed)}
              >
                {event.host_followed ? t("Following") : t("Follow")}
              </Button>
            )}
          </div>
        ) : null}
        <div
          data-testid="event-foot"
          className="mt-6 pb-28 md:mt-auto md:pb-6 md:pt-6 min-[880px]:pb-0"
        >
          {phase === "live" && event.live ? (
            <Link
              href={`/dashboard/live/${event.live.stream_id}`}
              className={clsx(
                FOOT,
                "bg-accent text-on-accent hover:bg-accent-pressed active:bg-accent-pressed active:scale-[0.98] motion-reduce:active:scale-100",
              )}
            >
              {t("Watch Live")}
            </Link>
          ) : phase === "ended" ? (
            <Link
              href="/dashboard/live?show=replays"
              className={clsx(
                FOOT,
                "bg-accent text-on-accent hover:bg-accent-pressed active:bg-accent-pressed active:scale-[0.98] motion-reduce:active:scale-100",
              )}
            >
              {t("Watch Replay")}
            </Link>
          ) : phase === "cancelled" ? (
            <Link
              href={EVENTS_HOME}
              className={clsx(
                FOOT,
                "bg-raised text-text hover:bg-hover active:bg-pressed",
              )}
            >
              {t("Find Other Events")}
            </Link>
          ) : (
            <Pressable
              type="button"
              onClick={() => {
                downloadEventIcs(event);
                showToast({
                  kind: "success",
                  message: N_("Added to your calendar"),
                });
              }}
              className={clsx(
                FOOT,
                "bg-accent text-on-accent hover:bg-accent-pressed active:bg-accent-pressed active:scale-[0.98] motion-reduce:active:scale-100",
              )}
            >
              {t("Add to Calendar")}
            </Pressable>
          )}
        </div>
      </div>
    </article>
  );
}

export function EventDetail({
  state,
  onRetry,
  onRsvp,
  onFollow,
  onChange,
  failure,
}: {
  state: Load<EventItem | null>;
  onRetry: () => void;
  onRsvp: (event: EventItem, next: RsvpState) => void;
  onFollow: (event: EventItem, on: boolean) => void;
  onChange?: (event: EventItem) => void;
  failure: string | null;
}) {
  const t = useT();
  if (state.status === "loading") return <EventDetailSkeleton />;
  if (state.status === "error") {
    return (
      <div data-testid="event-detail" data-state="error" className={PANE}>
        <PaneHeader title={t("Event")} />
        <AdsStateMessage
          bodyClassName="max-w-[280px]"
          kind={state.offline ? "offline" : "error"}
          className="my-auto"
          title={t("Couldn't load this event")}
          body={t("Check your connection and try again.")}
          actionLabel={t("Try Again")}
          onAction={onRetry}
        />
      </div>
    );
  }
  if (state.status === "denied" || !state.data) {
    return (
      <div data-testid="event-detail" data-state="denied" className={PANE}>
        <PaneHeader title={t("Event")} />
        <AdsStateMessage
          bodyClassName="max-w-[280px]"
          kind="denied"
          icon={Calendar}
          className="my-auto"
          title={t("This event isn't available")}
          body={t("It may have been removed, or it is not shared with you.")}
          actionLabel={t("Browse Events")}
          actionHref={EVENTS_HOME}
        />
      </div>
    );
  }
  return (
    <EventBody
      event={state.data}
      onRsvp={onRsvp}
      onFollow={onFollow}
      onChange={onChange}
      failure={failure}
    />
  );
}
