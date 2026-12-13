"use client";

// Live at scale on the web: the runway's running order a viewer shops from,
// the ticket gate, the notice a crowded room shows, the host's runway
// controls and the highlights of an ended show.
import { ButtonLink } from "@/components/ui/Button";
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import {
  Check,
  Clapperboard,
  Menu,
  Scissors,
  Shirt,
  Ticket,
  Users,
  X,
} from "@/components/icons";
import Link from "next/link";
import { useState, type ReactNode } from "react";
import { AdsStateMessage } from "@/components/ads/AdsStateMessage";
import { Button } from "@/components/ui/Button";
import { useHighlights, useHostRunway } from "@/controllers/use-live-scale";
import { formatMoney } from "@/lib/format";
import { WEB_TRY_ON_ROUTE, tryOnHref } from "@/lib/try-on-link";
import type { LiveLoad, LiveLook } from "@/models/entities/live";
import { StatePage } from "./live-page";
import { tNow, N_ } from "@/i18n/marker";

const PILL =
  "inline-flex h-9 cursor-pointer items-center gap-2 rounded-pill border border-on-media-soft px-3 text-caption font-semibold text-on-media transition-colors duration-120 ease-standard hover:bg-scrim/60 active:bg-scrim motion-reduce:transition-none";

const price = (look: LiveLook) =>
  look.price_minor !== null && look.currency
    ? formatMoney(look.price_minor, look.currency)
    : null;

/** The runway's looks over the room: tap one to open it. */
export function LookRail({
  looks,
  onOpen,
}: {
  looks: LiveLook[];
  onOpen: (look: LiveLook) => void;
}) {
  if (looks.length === 0) return null;
  return (
    <ul
      aria-label={tNow("Looks on this runway")}
      data-testid="live-look-rail"
      className="absolute inset-x-4 bottom-[258px] z-20 m-0 flex list-none gap-2 overflow-x-auto p-0 pb-1"
    >
      {looks.map((look) => (
        <li key={look.id} className="shrink-0">
          <Pressable
            type="button"
            data-testid="live-look"
            aria-current={look.current ? "true" : undefined}
            onClick={() => onOpen(look)}
            className={clsx(
              PILL,
              "h-12 max-w-[220px] ps-1.5",
              look.current ? "border-on-media bg-scrim/60" : "bg-media-pill",
            )}
          >
            {look.cover_url ? (
              // eslint-disable-next-line @next/next/no-img-element
              <img
                src={look.cover_url}
                alt=""
                className="size-9 shrink-0 rounded-lg object-cover"
              />
            ) : (
              <Shirt size={16} aria-hidden />
            )}
            <span className="flex min-w-0 flex-col items-start leading-tight">
              <span className="max-w-full truncate">{look.caption}</span>
              <span className="text-micro font-normal text-on-media-soft">
                {look.current
                  ? tNow("On the runway now")
                  : (price(look) ?? tNow("Look"))}
              </span>
            </span>
          </Pressable>
        </li>
      ))}
    </ul>
  );
}

/** A look opened from the stream: Order This and the look's own page. */
export function LiveLookCard({
  look,
  onClose,
}: {
  look: LiveLook;
  onClose: () => void;
}) {
  return (
    <div
      role="dialog"
      aria-label={look.caption}
      data-testid="live-look-card"
      className="absolute inset-x-4 bottom-4 z-30 flex flex-col gap-3 rounded-card bg-immersive-card p-4 text-on-media md:inset-x-7"
    >
      <div className="flex items-start gap-3">
        {look.cover_url ? (
          // eslint-disable-next-line @next/next/no-img-element
          <img
            src={look.cover_url}
            alt={look.caption}
            className="size-20 shrink-0 rounded-xl object-cover"
          />
        ) : null}
        <div className="min-w-0 flex-1">
          <p className="truncate font-display text-body font-bold">
            {look.caption}
          </p>
          <p className="truncate text-caption text-on-media-soft">
            {look.designer.display_name}
          </p>
          <p className="text-body font-semibold">
            {price(look) ?? tNow("Not for sale yet")}
          </p>
        </div>
        <Pressable
          type="button"
          aria-label={tNow("Close look")}
          onClick={onClose}
          className="grid size-9 cursor-pointer place-items-center rounded-pill transition-colors duration-120 ease-standard hover:bg-scrim/40 active:bg-scrim/60 motion-reduce:transition-none"
        >
          <X size={20} aria-hidden />
        </Pressable>
      </div>
      <div className="flex gap-2">
        {WEB_TRY_ON_ROUTE && look.try_on_ready ? (
          <Link
            href={tryOnHref(look.post_id)}
            className="inline-flex h-11 flex-1 cursor-pointer items-center justify-center rounded-card border border-on-media-soft text-body font-semibold transition-colors duration-120 ease-standard hover:bg-scrim/40 active:bg-scrim/60 motion-reduce:transition-none"
          >
            {tNow("Try On")}
          </Link>
        ) : null}
        {look.orderable ? (
          <ButtonLink
            kind="primary"
            size="md"
            href={`/p/${look.post_id}`}
            className="flex-1"
          >
            {tNow("Order This")}
          </ButtonLink>
        ) : null}
        <Link
          href={`/p/${look.post_id}`}
          className="inline-flex h-11 flex-1 cursor-pointer items-center justify-center rounded-card border border-on-media-soft text-body font-semibold transition-colors duration-120 ease-standard hover:bg-scrim/40 active:bg-scrim/60 motion-reduce:transition-none"
        >
          {tNow("Open Look")}
        </Link>
      </div>
    </div>
  );
}

/** What a room says when it is crowded: the chat narrows, the video does not. */
export function LoadNotice({ load }: { load: LiveLoad | undefined }) {
  if (!load || load.level === "normal") return null;
  const text =
    load.chat === "closed"
      ? tNow("A very full room: chat is closed, the show keeps playing")
      : load.chat === "followers"
        ? tNow("A full room: only followers and ticket holders can chat")
        : tNow("A busy room: chat is slower");
  return (
    <p
      role="status"
      data-testid="live-load-notice"
      className="absolute start-4 end-[64px] top-[72px] z-20 flex items-center gap-2 rounded-xl bg-immersive-card/95 px-3 py-2 text-caption text-on-media"
    >
      <Users size={16} aria-hidden className="shrink-0" />
      {text}
    </p>
  );
}

/** A ticketed room the viewer holds no ticket for. */
export function TicketGate({
  title,
  eventId,
  back,
  children,
}: {
  title: string;
  eventId: string | null;
  back: { label: string; href: string };
  /** What else may open the room (a press account's request for access). */
  children?: ReactNode;
}) {
  return (
    <StatePage
      title={tNow("Live")}
      back={back}
      testId="live-ticket"
      state="denied"
    >
      <AdsStateMessage
        bodyClassName="max-w-[280px]"
        kind="denied"
        icon={Ticket}
        title={tNow("This show needs a ticket")}
        body={tNow(
          "{title} is a ticketed show. Get a ticket and come back to watch it live and in replay.",
          { title: title },
        )}
        actionLabel={tNow("Get Ticket")}
        actionHref={
          eventId ? `/dashboard/events/${eventId}` : "/dashboard/events"
        }
      />
      {children}
    </StatePage>
  );
}

/** The host's runway controls over the broadcast: the next look, the running order, a clip. */
export function RunwayControls({
  runway,
  onOpenOrder,
}: {
  runway: ReturnType<typeof useHostRunway>;
  /** Absent when the host has no looks to order: the control is left out. */
  onOpenOrder?: () => void;
}) {
  const { looks, showNext, clipLast } = runway;
  return (
    <>
      <Pressable
        type="button"
        aria-label={tNow("Show next look")}
        disabled={looks.length === 0}
        onClick={() => void showNext()}
        className="grid size-9 cursor-pointer place-items-center rounded-pill text-on-media transition-colors duration-120 ease-standard hover:bg-scrim/40 active:bg-scrim/60 disabled:cursor-not-allowed disabled:opacity-40 motion-reduce:transition-none"
      >
        <Shirt size={22} aria-hidden />
      </Pressable>
      {onOpenOrder ? (
        <Pressable
          type="button"
          aria-label={tNow("Running Order")}
          onClick={onOpenOrder}
          className="grid size-9 cursor-pointer place-items-center rounded-pill text-on-media transition-colors duration-120 ease-standard hover:bg-scrim/40 active:bg-scrim/60 motion-reduce:transition-none"
        >
          <Menu size={22} aria-hidden />
        </Pressable>
      ) : null}
      <Pressable
        type="button"
        aria-label={tNow("Clip the last 30 seconds")}
        onClick={() => void clipLast(30)}
        className="grid size-9 cursor-pointer place-items-center rounded-pill text-on-media transition-colors duration-120 ease-standard hover:bg-scrim/40 active:bg-scrim/60 motion-reduce:transition-none"
      >
        <Scissors size={22} aria-hidden />
      </Pressable>
    </>
  );
}

/** What the host last did on the runway, or the look on now, under the header. */
export function RunwayNote({
  runway,
}: {
  runway: ReturnType<typeof useHostRunway>;
}) {
  const { looks, note } = runway;
  const current = looks.find((l) => l.current);
  const text =
    note === "look"
      ? tNow("Look shown to viewers")
      : note === "order"
        ? tNow("Running order saved")
        : note === "hidden"
          ? tNow("Comment hidden")
          : note === "muted"
            ? tNow("Viewer muted")
            : note === "clip"
              ? tNow("Clipping the last 30 seconds")
              : note === "failed"
                ? tNow("That didn’t work. Try again")
                : current
                  ? tNow("On the runway: {look}", { look: current.caption })
                  : "";
  return (
    <p
      role="status"
      data-testid="runway-note"
      className="absolute inset-x-4 top-[60px] z-20 text-caption text-on-media md:top-[84px]"
    >
      {text}
    </p>
  );
}

const STATUS: Record<string, string> = {
  requested: N_("Cutting"),
  ready: N_("Ready"),
  posting: N_("Posting"),
  posted: N_("Posted as a Reel"),
  failed: N_("Couldn't cut"),
};

const stamp = (s: number) =>
  `${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")}`;

/** The highlights of an ended show: post a ready clip as a reel. */
export function HighlightsPanel({ id }: { id: string }) {
  const { state, post, discard } = useHighlights(id);
  const [failed, setFailed] = useState(false);
  if (state.status !== "ready" || state.data.length === 0) return null;
  const act = async (run: () => Promise<void>) => {
    setFailed(false);
    try {
      await run();
    } catch {
      setFailed(true);
    }
  };
  return (
    <section
      aria-label={tNow("Highlights")}
      data-testid="live-highlights"
      className="flex flex-col gap-3"
    >
      <h2 className="font-display text-body font-bold text-text-1">
        {tNow("Highlights")}
      </h2>
      {failed ? (
        <p role="alert" className="text-caption text-error">
          {tNow("That didn’t work. Try again.")}
        </p>
      ) : null}
      <ul className="m-0 flex list-none flex-col gap-2 p-0">
        {state.data.map((h) => (
          <li
            key={h.id}
            className="flex items-center gap-3 rounded-card border border-border bg-surface p-3"
          >
            <Clapperboard
              size={20}
              aria-hidden
              className="shrink-0 text-text-2"
            />
            <div className="min-w-0 flex-1">
              <p className="truncate text-body font-semibold text-text-1">
                {h.caption ||
                  (h.source === "auto" ? tNow("Picked for you") : tNow("Clip"))}
              </p>
              <p className="text-caption text-text-2">
                {tNow("{stamp} to {stamp2} · {value}", {
                  stamp: stamp(h.start_s),
                  stamp2: stamp(h.end_s),
                  value: STATUS[h.status],
                })}
              </p>
            </div>
            {h.status === "posted" ? (
              <Check
                size={18}
                aria-label={tNow("Posted")}
                className="text-success"
              />
            ) : (
              <>
                <Button
                  kind="secondary"
                  size="sm"
                  disabled={h.status !== "ready"}
                  onClick={() => void act(() => post(h.id))}
                >
                  {tNow("Post as Reel")}
                </Button>
                <Button
                  kind="secondary"
                  size="sm"
                  aria-label={tNow("Discard highlight {stamp}", {
                    stamp: stamp(h.start_s),
                  })}
                  onClick={() => void act(() => discard(h.id))}
                >
                  {tNow("Discard")}
                </Button>
              </>
            )}
          </li>
        ))}
      </ul>
    </section>
  );
}
