// Fashion Weeks and Runways rows: a typed copy of research/fashion-events.json (4 Dec 2026).
// Edition dates are stored, never the line shown: dateLine() derives it from today.
export type FashionEventKind =
  | "fashion week"
  | "festival with fashion parade"
  | "designer showcase"
  | "runway show"
  | "other";

export type LinkLabel = "Organiser Site" | "Organiser Profile" | "Event Page";

export type EventMonth = 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12;

/** First and last day of an edition, each YYYY-MM-DD, or YYYY-MM when the days are not confirmed. */
export interface EditionDates {
  start: string;
  end: string;
}

export interface FashionEvent {
  /** Short public name, shown as the heading. */
  name: string;
  /** Long form used only as the link's accessible label. */
  accessibleName?: string;
  kind: FashionEventKind;
  city: string;
  region: string;
  country: string;
  /** Typical month of the edition. */
  month: EventMonth;
  linkUrl: string;
  linkLabel: LinkLabel;
  /** Next confirmed edition, or null. */
  next: EditionDates | null;
  /** Latest confirmed edition, or null. */
  latest: EditionDates | null;
  featured: boolean;
}

export const MONTH_NAMES = [
  "January",
  "February",
  "March",
  "April",
  "May",
  "June",
  "July",
  "August",
  "September",
  "October",
  "November",
  "December",
] as const;

export const MONTH_ABBREVIATIONS = [
  "Jan",
  "Feb",
  "Mar",
  "Apr",
  "May",
  "Jun",
  "Jul",
  "Aug",
  "Sep",
  "Oct",
  "Nov",
  "Dec",
] as const;

export const ALL_MONTHS: readonly EventMonth[] = [
  1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12,
];

// Array order is display order inside a month.
export const FASHION_EVENTS: readonly FashionEvent[] = [
  {
    name: "Egbaliganza",
    accessibleName: "Egbaliganza (Lisabi Festival grand finale)",
    kind: "designer showcase",
    city: "Abeokuta",
    region: "Ogun",
    country: "Nigeria",
    month: 3,
    linkUrl: "https://lisabifestival.com/activities-events/",
    linkLabel: "Event Page",
    next: null,
    latest: { start: "2026-03-28", end: "2026-03-28" },
    featured: false,
  },
  {
    name: "Woven Threads",
    accessibleName: "Woven Threads (Lagos Fashion Week programme)",
    kind: "other",
    city: "Lagos",
    region: "Lagos",
    country: "Nigeria",
    month: 4,
    linkUrl: "https://lagosfashionweek.ng/woven-threads-vii",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2026-04-09", end: "2026-04-12" },
    featured: false,
  },
  {
    name: "Ibadan Urban Fashion Week",
    accessibleName:
      "Ibadan Urban Fashion Week (IUFW, listed on the organiser page as Ibadan Urban Fashion WKND)",
    kind: "fashion week",
    city: "Ibadan",
    region: "Oyo",
    country: "Nigeria",
    month: 4,
    linkUrl: "https://ibadanurbanfashionweek.com",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2025-04", end: "2025-04" },
    featured: false,
  },
  {
    name: "The Week of Fashion South Africa",
    accessibleName:
      "The Week of Fashion South Africa (formerly SA Menswear Week)",
    kind: "fashion week",
    city: "Cape Town",
    region: "Western Cape",
    country: "South Africa",
    month: 4,
    linkUrl: "https://www.menswearweek.co.za",
    linkLabel: "Organiser Site",
    next: { start: "2027-04-21", end: "2027-04-24" },
    latest: { start: "2026-04", end: "2026-04" },
    featured: false,
  },
  {
    name: "Epic Fashion Week",
    accessibleName: "Epic Fashion Week (formerly Epic Show)",
    kind: "fashion week",
    city: "Lagos",
    region: "Lagos",
    country: "Nigeria",
    month: 5,
    linkUrl: "https://fashionsfinestafrica.com/epic-show-2026/",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2026-05-23", end: "2026-05-24" },
    featured: true,
  },
  {
    name: "Uyo Fashion Week",
    accessibleName: "Uyo Fashion Week",
    kind: "fashion week",
    city: "Uyo",
    region: "Akwa Ibom",
    country: "Nigeria",
    month: 5,
    linkUrl: "https://www.uyofashionweek.com",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2026-05", end: "2026-05" },
    featured: true,
  },
  {
    name: "MAFEST",
    accessibleName: "Meet Africa Fashion Festival (MAFEST)",
    kind: "festival with fashion parade",
    city: "Asaba",
    region: "Delta",
    country: "Nigeria",
    month: 5,
    linkUrl: "https://meetafricafashionfestival.com/",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2025-05", end: "2025-05" },
    featured: false,
  },
  {
    name: "Coal City Fashion Experience",
    accessibleName: "Coal City Fashion Experience",
    kind: "fashion week",
    city: "Enugu",
    region: "Enugu",
    country: "Nigeria",
    month: 6,
    linkUrl: "https://coalcityfashionexperience.com/",
    linkLabel: "Organiser Site",
    next: null,
    latest: null,
    featured: false,
  },
  {
    name: "Africa Fashion Up",
    accessibleName: "Africa Fashion Up",
    kind: "runway show",
    city: "Paris",
    region: "Ile-de-France",
    country: "France",
    month: 6,
    linkUrl: "https://africafashionup.com/edition2026/",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2026-06-26", end: "2026-06-26" },
    featured: false,
  },
  {
    name: "Africa Fashion Week London",
    accessibleName: "Africa Fashion Week London (AFWL)",
    kind: "fashion week",
    city: "London",
    region: "England",
    country: "United Kingdom",
    month: 8,
    linkUrl:
      "https://www.africafashionweeklondonuk.com/afwl-news/new-postafwl2026-programme",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2026-08-17", end: "2026-08-23" },
    featured: true,
  },
  {
    name: "African Fashion Week Toronto",
    accessibleName: "African Fashion Week Toronto (AFWT)",
    kind: "fashion week",
    city: "Toronto",
    region: "Ontario",
    country: "Canada",
    month: 8,
    linkUrl: "https://www.afwt.ca",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2026-08-20", end: "2026-08-23" },
    featured: false,
  },
  {
    name: "The Lagos Bridal Show",
    accessibleName: "The Lagos Bridal Show",
    kind: "runway show",
    city: "Lagos",
    region: "Lagos",
    country: "Nigeria",
    month: 9,
    linkUrl: "https://www.thelagosbridalshow.com",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2026-09-24", end: "2026-09-25" },
    featured: false,
  },
  {
    name: "Lagos Fashion Week",
    accessibleName: "Lagos Fashion Week",
    kind: "fashion week",
    city: "Lagos",
    region: "Lagos",
    country: "Nigeria",
    month: 10,
    linkUrl: "https://lagosfashionweek.ng",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2026-10-28", end: "2026-11-01" },
    featured: true,
  },
  {
    name: "Nigeria Fashion Week",
    accessibleName: "Nigeria Fashion Week (with Nigeria Fashion Awards)",
    kind: "fashion week",
    city: "Abuja",
    region: "FCT",
    country: "Nigeria",
    month: 10,
    linkUrl: "https://nigeriafashionweek.ng",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2026-10-02", end: "2026-10-04" },
    featured: true,
  },
  {
    name: "Fashion Fables Runway Africa",
    accessibleName: "Fashion Fables Runway Africa (FFRA)",
    kind: "runway show",
    city: "Abuja",
    region: "FCT",
    country: "Nigeria",
    month: 10,
    linkUrl: "https://fashionfablesrunwayafrica.com",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2026-10-18", end: "2026-10-18" },
    featured: false,
  },
  {
    name: "South African Fashion Week",
    accessibleName: "South African Fashion Week (SAFW)",
    kind: "fashion week",
    city: "Johannesburg",
    region: "Gauteng",
    country: "South Africa",
    month: 10,
    linkUrl: "https://www.safashionweek.co.za",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2026-10", end: "2026-10" },
    featured: false,
  },
  {
    name: "GTCO Fashion Weekend",
    accessibleName: "GTCO Fashion Weekend (GTCO Fashion Collective)",
    kind: "other",
    city: "Lagos",
    region: "Lagos",
    country: "Nigeria",
    month: 11,
    linkUrl: "https://fashioncollective.gtcoplc.com/",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2026-11-07", end: "2026-11-08" },
    featured: true,
  },
  {
    name: "Runway Coterie",
    accessibleName: "Runway Coterie at Entertainment Week Africa",
    kind: "designer showcase",
    city: "Lagos",
    region: "Lagos",
    country: "Nigeria",
    month: 11,
    linkUrl: "https://ewafrica.com",
    linkLabel: "Event Page",
    next: null,
    latest: { start: "2026-11-19", end: "2026-11-19" },
    featured: false,
  },
  {
    name: "AFFEST",
    accessibleName: "Arewa Fashion and Food Festival (AFFEST)",
    kind: "festival with fashion parade",
    city: "Kaduna",
    region: "Kaduna",
    country: "Nigeria",
    month: 11,
    linkUrl: "https://www.affest.com.ng",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2026-11-06", end: "2026-11-07" },
    featured: false,
  },
  {
    name: "KAFART",
    accessibleName: "Kaduna Fashion and Art Festival (KAFART)",
    kind: "designer showcase",
    city: "Kaduna",
    region: "Kaduna",
    country: "Nigeria",
    month: 11,
    linkUrl: "https://kafartng.org",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2026-11-19", end: "2026-11-22" },
    featured: false,
  },
  {
    name: "Soweto Fashion Week",
    accessibleName: "Soweto Fashion Week",
    kind: "fashion week",
    city: "Soweto",
    region: "Gauteng",
    country: "South Africa",
    month: 11,
    linkUrl: "https://www.sowetofashionweek.co.za",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2026-11-05", end: "2026-11-07" },
    featured: false,
  },
  {
    name: "Africa Fashion Week Nigeria",
    accessibleName: "Africa Fashion Week Nigeria (AFWN)",
    kind: "fashion week",
    city: "Lagos",
    region: "Lagos",
    country: "Nigeria",
    month: 12,
    linkUrl: "https://www.africafashionweeknigeria.com",
    linkLabel: "Organiser Site",
    next: { start: "2026-12-12", end: "2026-12-13" },
    latest: null,
    featured: true,
  },
  {
    name: "Edo Carnival",
    accessibleName: "Edo Carnival",
    kind: "festival with fashion parade",
    city: "Benin City",
    region: "Edo",
    country: "Nigeria",
    month: 12,
    linkUrl: "https://edocarnival.com/",
    linkLabel: "Organiser Site",
    next: { start: "2026-12-13", end: "2026-12-26" },
    latest: null,
    featured: false,
  },
  {
    name: "Dakar Fashion Week",
    accessibleName: "Dakar Fashion Week",
    kind: "fashion week",
    city: "Dakar",
    region: "Dakar",
    country: "Senegal",
    month: 12,
    linkUrl: "https://dakarfashionweek.com",
    linkLabel: "Organiser Site",
    next: { start: "2026-12-01", end: "2026-12-06" },
    latest: null,
    featured: false,
  },
  {
    name: "Accra Fashion Week",
    accessibleName: "Accra Fashion Week",
    kind: "fashion week",
    city: "Accra",
    region: "Greater Accra",
    country: "Ghana",
    month: 12,
    linkUrl: "https://www.accrafashionweek.org",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2025-12-16", end: "2025-12-21" },
    featured: false,
  },
  {
    name: "African Fashion Week Miami",
    accessibleName: "African Fashion Week Miami (AfriKin)",
    kind: "runway show",
    city: "North Miami",
    region: "Florida",
    country: "United States",
    month: 12,
    linkUrl: "https://afrikin.org/afrikin-fashion.html",
    linkLabel: "Organiser Site",
    next: { start: "2026-12-06", end: "2026-12-06" },
    latest: null,
    featured: false,
  },
];

// Display order of the featured strip; the featured flag in the data decides membership.
export const FEATURED_NAMES: readonly string[] = [
  "Lagos Fashion Week",
  "Nigeria Fashion Week",
  "GTCO Fashion Weekend",
  "Africa Fashion Week Nigeria",
  "Epic Fashion Week",
  "Uyo Fashion Week",
  "Africa Fashion Week London",
];

// Months the collapsed calendar shows, counted from the current month.
export const COLLAPSED_MONTH_COUNT = 4;

export interface MonthGroup {
  month: EventMonth;
  name: (typeof MONTH_NAMES)[number];
  events: FashionEvent[];
}

export function featuredEvents(
  events: readonly FashionEvent[] = FASHION_EVENTS,
): FashionEvent[] {
  return FEATURED_NAMES.flatMap((name) => {
    const found = events.find((event) => event.name === name && event.featured);
    return found ? [found] : [];
  });
}

export function eventLocation(event: FashionEvent): string {
  return event.country === "Nigeria"
    ? event.city
    : `${event.city}, ${event.country}`;
}

/** Name read out by the organiser link: the long form when the data holds one. */
export function eventLinkName(event: FashionEvent): string {
  return event.accessibleName ?? event.name;
}

const CALENDAR_ZONE = "Africa/Lagos";

/** Today's calendar date (YYYY-MM-DD) in Lagos for the given instant. */
export function todayIso(now: Date = new Date()): string {
  return new Intl.DateTimeFormat("en-CA", {
    timeZone: CALENDAR_ZONE,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(now);
}

/** Month of a YYYY-MM-DD date, 1 to 12. */
export function monthOf(iso: string): EventMonth {
  return Number(iso.slice(5, 7)) as EventMonth;
}

function firstDay(date: string): string {
  return date.length === 7 ? `${date}-01` : date;
}

function lastDay(date: string): string {
  if (date.length !== 7) return date;
  const [year, month] = date.split("-").map(Number);
  const days = new Date(Date.UTC(year, month, 0)).getUTCDate();
  return `${date}-${String(days).padStart(2, "0")}`;
}

type EditionState = "past" | "current" | "future";

function editionState(edition: EditionDates, today: string): EditionState {
  if (lastDay(edition.end) < today) return "past";
  return firstDay(edition.start) > today ? "future" : "current";
}

function dayMonthYear(date: string): [string, string, string] {
  const [year, month, day] = date.split("-");
  return [String(Number(day)), MONTH_ABBREVIATIONS[Number(month) - 1], year];
}

function monthYear(date: string): [string, string] {
  return [MONTH_ABBREVIATIONS[Number(date.slice(5, 7)) - 1], date.slice(0, 4)];
}

/** "9 to 12 Apr 2026", "28 Oct to 1 Nov 2026", "Apr 2025", "28 Mar 2026". */
export function formatEdition({ start, end }: EditionDates): string {
  if (start.length === 7) {
    const [startMonth, startYear] = monthYear(start);
    const [endMonth, endYear] = monthYear(end);
    if (start === end) return `${startMonth} ${startYear}`;
    return startYear === endYear
      ? `${startMonth} to ${endMonth} ${endYear}`
      : `${startMonth} ${startYear} to ${endMonth} ${endYear}`;
  }
  const [startDay, startMonth, startYear] = dayMonthYear(start);
  const [endDay, endMonth, endYear] = dayMonthYear(end);
  if (start === end) return `${startDay} ${startMonth} ${startYear}`;
  if (startYear !== endYear) {
    return `${startDay} ${startMonth} ${startYear} to ${endDay} ${endMonth} ${endYear}`;
  }
  return startMonth === endMonth
    ? `${startDay} to ${endDay} ${endMonth} ${endYear}`
    : `${startDay} ${startMonth} to ${endDay} ${endMonth} ${endYear}`;
}

/**
 * The one date line, derived from today (YYYY-MM-DD): an edition on now reads
 * "On now", the soonest edition still to start "Next edition", else the most
 * recent finished one "Latest edition", else "Typically <Month>".
 */
export function dateLine(event: FashionEvent, today: string): string {
  const editions = [event.next, event.latest].filter(
    (edition): edition is EditionDates => edition !== null,
  );
  const inState = (state: EditionState) =>
    editions.filter((edition) => editionState(edition, today) === state);
  const [current] = inState("current");
  if (current) return `On now ${formatEdition(current)}`;
  const [upcoming] = inState("future").sort((a, b) =>
    firstDay(a.start).localeCompare(firstDay(b.start)),
  );
  if (upcoming) return `Next edition ${formatEdition(upcoming)}`;
  const [finished] = inState("past").sort((a, b) =>
    lastDay(b.end).localeCompare(lastDay(a.end)),
  );
  if (finished) return `Latest edition ${formatEdition(finished)}`;
  return `Typically ${MONTH_NAMES[event.month - 1]}`;
}

/** Months in calendar order from `start` forward, wrapping after December. */
export function monthsFrom(start: EventMonth): EventMonth[] {
  return ALL_MONTHS.map(
    (_, offset) => (((start - 1 + offset) % 12) + 1) as EventMonth,
  );
}

/** Months with at least one event, counted from `start` forward and wrapping; rows keep array order. */
export function groupByMonth(
  events: readonly FashionEvent[],
  start: EventMonth,
): MonthGroup[] {
  return monthsFrom(start).flatMap((month) => {
    const inMonth = events.filter((event) => event.month === month);
    return inMonth.length > 0
      ? [{ month, name: MONTH_NAMES[month - 1], events: inMonth }]
      : [];
  });
}

/** The groups the collapsed calendar shows: the first four months that have events. */
export function collapsedGroups(groups: readonly MonthGroup[]): MonthGroup[] {
  return groups.slice(0, COLLAPSED_MONTH_COUNT);
}
