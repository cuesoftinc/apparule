"use client";

// Fashion Weeks and Runways (Figma file A, section 266:2747 desktop and
// 267:2920 phone): featured strip, month-by-month calendar, expand control.
// Every row comes from data/fashion-events.ts; the section implies no
// organiser relationship, links open the event's own page.
import { useState, useSyncExternalStore } from "react";
import { ArrowRight } from "lucide-react";
import { Button } from "@/components/ui/Button";
import { Chip } from "@/components/ui/Chip";
import {
  FASHION_EVENTS,
  MONTH_ABBREVIATIONS,
  collapsedGroups,
  eventLinkName,
  eventLocation,
  featuredEvents,
  groupByMonth,
  monthOf,
  monthsFrom,
  type EventMonth,
  type FashionEvent,
} from "@/data/fashion-events";

const MONTHS_ID = "fashion-months";
const noSubscription = () => () => {};
const FIRST_RENDER_START: EventMonth = 1;

// January until hydration, then the current month; a test can inject the date.
function useStartMonth(today?: Date): EventMonth {
  return useSyncExternalStore(
    noSubscription,
    () => monthOf(today ?? new Date()),
    () => (today ? monthOf(today) : FIRST_RENDER_START),
  );
}

function monthAnchor(month: EventMonth): string {
  return `fashion-month-${month}`;
}

function scrollToMonth(month: EventMonth): void {
  const reduce =
    typeof window.matchMedia === "function" &&
    window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  document
    .getElementById(monthAnchor(month))
    ?.scrollIntoView({ behavior: reduce ? "auto" : "smooth", block: "start" });
}

function OrganiserLink({
  event,
  className,
}: {
  event: FashionEvent;
  className: string;
}) {
  return (
    <a
      href={event.linkUrl}
      target="_blank"
      rel="noopener noreferrer"
      aria-label={`${event.linkLabel}, ${eventLinkName(event)} (opens in a new tab)`}
      className={`inline-flex cursor-pointer items-center gap-1 rounded-sm py-1 font-semibold text-brand-mark underline-offset-2 transition-opacity duration-120 ease-standard hover:underline active:opacity-70 motion-reduce:transition-none ${className}`}
    >
      {event.linkLabel}
      <ArrowRight size={16} aria-hidden="true" />
    </a>
  );
}

function FeaturedCard({ event }: { event: FashionEvent }) {
  return (
    <li
      data-testid="featured-event"
      className="w-[280px] shrink-0 snap-start md:w-auto"
    >
      <div className="flex h-full flex-col gap-4 rounded-[20px] border border-border bg-bg-elev p-6">
        <span
          aria-hidden="true"
          className="grid size-12 place-items-center rounded-xl bg-brand-mark/5 text-body-lg font-medium text-brand-mark ring-1 ring-brand-mark/20"
        >
          {MONTH_ABBREVIATIONS[event.month - 1]}
        </span>
        <div className="flex min-h-[88px] flex-col gap-1">
          <h4 className="text-body-lg font-semibold text-text">{event.name}</h4>
          <p className="text-body font-semibold text-text-2">
            {eventLocation(event)}
          </p>
          <p className="text-micro text-text-2">{event.dateLine}</p>
        </div>
        <OrganiserLink event={event} className="text-body" />
      </div>
    </li>
  );
}

function AboutDates({ className }: { className: string }) {
  return (
    <div
      className={`flex flex-col gap-3 rounded-[20px] border border-border bg-bg-elev p-6 ${className}`}
    >
      <p className="text-micro font-semibold text-brand-mark">
        About the Dates
      </p>
      <p className="text-body-lg font-medium text-text">
        Typical Months, Latest Editions
      </p>
      <p className="text-body text-text-2">
        Months are each event&apos;s typical month and dates are its next or
        latest confirmed edition. Listed for information only; each link opens
        the event&apos;s own page.
      </p>
    </div>
  );
}

function EventRow({ event }: { event: FashionEvent }) {
  return (
    <li
      data-testid="calendar-event"
      className="flex flex-col gap-1.5 rounded-xl p-3"
    >
      <h5 className="text-body font-semibold text-text">{event.name}</h5>
      <p className="text-micro text-text-2">
        {eventLocation(event)} · {event.dateLine}
      </p>
      <OrganiserLink event={event} className="self-start text-micro" />
    </li>
  );
}

export function FashionCalendar({ today }: { today?: Date }) {
  const [expanded, setExpanded] = useState(false);
  const [chosenMonth, setChosenMonth] = useState<EventMonth | null>(null);
  const startMonth = useStartMonth(today);
  const allGroups = groupByMonth(FASHION_EVENTS, startMonth);
  const groups = expanded ? allGroups : collapsedGroups(allGroups);
  const activeMonth = chosenMonth ?? groups[0]?.month ?? null;
  const chipMonths = monthsFrom(startMonth);
  const featured = featuredEvents();

  return (
    <section
      id="fashion-weeks"
      aria-labelledby="fashion-weeks-heading"
      className="mx-auto w-full max-w-[1128px] scroll-mt-20 px-6 py-12"
    >
      <div className="flex max-w-[720px] flex-col gap-2 md:gap-3">
        <p className="text-micro font-semibold text-brand-mark">
          Runway Calendar
        </p>
        <h2
          id="fashion-weeks-heading"
          className="text-title-lg font-bold text-text md:text-display"
        >
          Fashion Weeks and Runways
        </h2>
        <p className="text-body text-text-2 md:text-body-lg">
          The yearly Nigerian and African fashion events we follow, by typical
          month, each with a link to its organiser.
        </p>
      </div>

      <div className="mt-10 flex flex-col gap-4">
        <h3 className="text-title-lg font-bold text-text">Featured Events</h3>
        <ul
          data-testid="featured-strip"
          className="-mx-6 flex snap-x gap-4 overflow-x-auto px-6 pb-2 md:mx-0 md:grid md:grid-cols-2 md:overflow-visible md:px-0 md:pb-0 lg:grid-cols-4"
        >
          {featured.map((event) => (
            <FeaturedCard key={event.name} event={event} />
          ))}
          <li className="hidden md:block">
            <AboutDates className="h-full" />
          </li>
        </ul>
      </div>

      <div className="mt-10 flex flex-col gap-4">
        <h3 className="text-title-lg font-bold text-text">Month by Month</h3>
        <nav
          aria-label="Jump to month"
          className="-mx-6 flex gap-2 overflow-x-auto px-6 pb-1 md:hidden"
        >
          {chipMonths.map((month) => {
            const abbreviation = MONTH_ABBREVIATIONS[month - 1];
            const enabled = groups.some((group) => group.month === month);
            const selected = enabled && activeMonth === month;
            return (
              <Chip
                key={abbreviation}
                label={abbreviation}
                kind={selected ? "selected" : "default"}
                disabled={!enabled}
                className={
                  selected
                    ? "shrink-0"
                    : "shrink-0 enabled:hover:border-text-2 enabled:active:bg-text-2/10"
                }
                onClick={() => {
                  setChosenMonth(month);
                  scrollToMonth(month);
                }}
              />
            );
          })}
        </nav>
        <ol id={MONTHS_ID} className="flex flex-col gap-4">
          {groups.map((group) => (
            <li
              key={group.month}
              id={monthAnchor(group.month)}
              data-testid="month-group"
              className="flex scroll-mt-24 flex-col gap-3 rounded-[20px] border border-border bg-bg-elev p-4 md:flex-row md:gap-6 md:p-6"
            >
              <div className="flex items-center justify-between md:w-40 md:shrink-0 md:flex-col md:items-start md:justify-start md:gap-2">
                <h4 className="text-title-lg font-bold text-text">
                  {group.name}
                </h4>
                <span className="rounded-pill bg-text-2/10 px-3 py-1.5 text-micro font-semibold text-text">
                  {group.events.length}{" "}
                  {group.events.length === 1 ? "Event" : "Events"}
                </span>
              </div>
              <ul className="grid flex-1 gap-1 md:grid-cols-2 md:gap-4 lg:grid-cols-3">
                {group.events.map((event) => (
                  <EventRow key={event.name} event={event} />
                ))}
              </ul>
            </li>
          ))}
        </ol>
        <div className="flex justify-center">
          <Button
            kind="quiet"
            className="w-full md:w-[280px]"
            aria-expanded={expanded}
            aria-controls={MONTHS_ID}
            onClick={() => setExpanded((open) => !open)}
          >
            {expanded ? "Show Fewer Events" : "Show All Events"}
          </Button>
        </div>
      </div>

      <AboutDates className="mt-10 md:hidden" />
    </section>
  );
}
