"use client";

// Who can watch a live (Go Live setup): free, or ticketed through one of the
// host's published events. The event's ticket tiers are shown, with a way to
// add them; a ticketed show needs at least one.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import Link from "next/link";
import { Sheet } from "@/components/ui/Sheet";
import { useEventTiers, useMyEvents } from "@/controllers/use-tickets";
import { formatMoney } from "@/lib/format";
import type { EventItem } from "@/models/entities/live";
import type { TicketTier } from "@/models/entities/ticketing";
import { tNow } from "@/i18n/marker";

/** The access a host chose: free, or ticketed through an event. */
export type AccessChoice =
  { kind: "free" } | { kind: "ticketed"; event: EventItem };

export const FREE: AccessChoice = { kind: "free" };

export const accessLabel = (a: AccessChoice) =>
  a.kind === "free"
    ? tNow("Free")
    : tNow("Ticketed · {event}", { event: a.event.title });

function Radio({ on }: { on: boolean }) {
  return (
    <span
      aria-hidden
      className={clsx(
        "grid size-5 shrink-0 place-items-center rounded-pill border-2",
        on ? "border-accent" : "border-line-strong",
      )}
    >
      {on ? <span className="size-2.5 rounded-pill bg-accent" /> : null}
    </span>
  );
}

const ROW =
  "flex w-full cursor-pointer items-center gap-3 rounded-card px-2 py-2.5 text-start transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none";

function Tiers({
  eventId,
  state,
}: {
  eventId: string;
  state: ReturnType<typeof useEventTiers>["state"];
}) {
  if (state.status === "loading") {
    return (
      <p className="px-2 text-caption text-text-2" aria-busy="true">
        {tNow("Reading the ticket tiers")}
      </p>
    );
  }
  const tiers: TicketTier[] = state.status === "ready" ? state.data : [];
  return (
    <div data-testid="access-tiers" className="mt-1 flex flex-col gap-1 px-2">
      {tiers.length === 0 ? (
        <p role="status" className="text-caption font-semibold text-text">
          {tNow("Add ticket tiers first")}
        </p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-1 p-0">
          {tiers.map((t) => (
            <li
              key={t.id}
              className="flex justify-between gap-3 text-caption text-text"
            >
              <span className="truncate">{t.name}</span>
              <span className="shrink-0 text-text-2">
                {t.price_minor === 0
                  ? tNow("Free")
                  : formatMoney(t.price_minor, t.currency)}{" "}
                · {t.remaining} {tNow("left")}
              </span>
            </li>
          ))}
        </ul>
      )}
      <Link
        href={`/dashboard/events/${eventId}/tickets`}
        className="text-caption font-semibold text-accent"
      >
        {tiers.length === 0
          ? tNow("Add Ticket Tiers")
          : tNow("Edit Ticket Tiers")}
      </Link>
    </div>
  );
}

/** The access sheet. `onSelect` fires with the choice; the sheet closes after. */
export function AccessDialog({
  open,
  onOpenChange,
  value,
  onSelect,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  value: AccessChoice;
  onSelect: (choice: AccessChoice) => void;
}) {
  const { state } = useMyEvents();
  const chosen = value.kind === "ticketed" ? value.event.id : null;
  const tiers = useEventTiers(chosen, true);
  // Done waits for a tier: the server is never the first to refuse an event with none.
  const ready = tiers.state.status === "ready" && tiers.state.data.length > 0;
  const events =
    state.status === "ready"
      ? state.data.filter((e) => e.status === "published")
      : [];
  return (
    <Sheet
      open={open}
      onOpenChange={onOpenChange}
      title={tNow("Who Can Watch")}
      centered
    >
      <div
        role="radiogroup"
        aria-label={tNow("Who can watch")}
        className="flex flex-col"
      >
        <Pressable
          type="button"
          role="radio"
          aria-checked={value.kind === "free"}
          onClick={() => {
            onSelect(FREE);
            onOpenChange(false);
          }}
          className={ROW}
        >
          <Radio on={value.kind === "free"} />
          <span className="text-body font-semibold text-text">
            {tNow("Free")}
          </span>
          <span className="text-caption text-text-2">
            {tNow("Anyone can watch")}
          </span>
        </Pressable>
        <p className="mt-3 px-2 text-caption font-semibold text-text-2">
          {tNow("Ticketed, through one of your events")}
        </p>
        {state.status === "loading" ? (
          <p className="px-2 py-2 text-caption text-text-2" aria-busy="true">
            {tNow("Reading your events")}
          </p>
        ) : events.length === 0 ? (
          <p
            data-testid="access-no-events"
            className="px-2 py-2 text-caption text-text-2"
          >
            {tNow(
              "You have no published events. Publish one to sell tickets to a show.",
            )}
          </p>
        ) : (
          events.map((event) => {
            const on = value.kind === "ticketed" && value.event.id === event.id;
            return (
              <div key={event.id}>
                <Pressable
                  type="button"
                  role="radio"
                  aria-checked={on}
                  onClick={() => onSelect({ kind: "ticketed", event })}
                  className={ROW}
                >
                  <Radio on={on} />
                  <span className="min-w-0 truncate text-body font-semibold text-text">
                    {event.title}
                  </span>
                </Pressable>
                {on ? <Tiers eventId={event.id} state={tiers.state} /> : null}
              </div>
            );
          })
        )}
      </div>
      {value.kind === "ticketed" ? (
        <Pressable
          type="button"
          disabled={!ready}
          onClick={() => onOpenChange(false)}
          className="mt-4 h-11 w-full cursor-pointer rounded-card bg-accent text-[15px] font-bold text-on-accent transition-colors duration-120 ease-standard hover:bg-accent-pressed active:bg-accent-pressed disabled:cursor-not-allowed disabled:opacity-40 disabled:hover:bg-accent motion-reduce:transition-none"
        >
          {tNow("Done")}
        </Pressable>
      ) : null}
    </Sheet>
  );
}
