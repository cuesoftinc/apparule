// Fashion Weeks and Runways slideshow rows: a typed copy of research/fashion-events.json (4 Dec 2026).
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
    kind: "designer showcase",
    city: "Abeokuta",
    region: "Ogun",
    country: "Nigeria",
    month: 3,
    linkUrl: "https://lisabifestival.com/activities-events/",
    linkLabel: "Event Page",
    next: null,
    latest: { start: "2026-03-28", end: "2026-03-28" },
  },
  {
    name: "Woven Threads",
    kind: "other",
    city: "Lagos",
    region: "Lagos",
    country: "Nigeria",
    month: 4,
    linkUrl: "https://lagosfashionweek.ng/woven-threads-vii",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2026-04-09", end: "2026-04-12" },
  },
  {
    name: "Ibadan Urban Fashion Week",
    kind: "fashion week",
    city: "Ibadan",
    region: "Oyo",
    country: "Nigeria",
    month: 4,
    linkUrl: "https://ibadanurbanfashionweek.com",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2025-04", end: "2025-04" },
  },
  {
    name: "The Week of Fashion South Africa",
    kind: "fashion week",
    city: "Cape Town",
    region: "Western Cape",
    country: "South Africa",
    month: 4,
    linkUrl: "https://www.menswearweek.co.za",
    linkLabel: "Organiser Site",
    next: { start: "2027-04-21", end: "2027-04-24" },
    latest: { start: "2026-04", end: "2026-04" },
  },
  {
    name: "Epic Fashion Week",
    kind: "fashion week",
    city: "Lagos",
    region: "Lagos",
    country: "Nigeria",
    month: 5,
    linkUrl: "https://fashionsfinestafrica.com/epic-show-2026/",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2026-05-23", end: "2026-05-24" },
  },
  {
    name: "Uyo Fashion Week",
    kind: "fashion week",
    city: "Uyo",
    region: "Akwa Ibom",
    country: "Nigeria",
    month: 5,
    linkUrl: "https://www.uyofashionweek.com",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2026-05", end: "2026-05" },
  },
  {
    name: "MAFEST",
    kind: "festival with fashion parade",
    city: "Asaba",
    region: "Delta",
    country: "Nigeria",
    month: 5,
    linkUrl: "https://meetafricafashionfestival.com/",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2025-05", end: "2025-05" },
  },
  {
    name: "Coal City Fashion Experience",
    kind: "fashion week",
    city: "Enugu",
    region: "Enugu",
    country: "Nigeria",
    month: 6,
    linkUrl: "https://coalcityfashionexperience.com/",
    linkLabel: "Organiser Site",
    next: null,
    latest: null,
  },
  {
    name: "Africa Fashion Up",
    kind: "runway show",
    city: "Paris",
    region: "Ile-de-France",
    country: "France",
    month: 6,
    linkUrl: "https://africafashionup.com/edition2026/",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2026-06-26", end: "2026-06-26" },
  },
  {
    name: "Africa Fashion Week London",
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
  },
  {
    name: "African Fashion Week Toronto",
    kind: "fashion week",
    city: "Toronto",
    region: "Ontario",
    country: "Canada",
    month: 8,
    linkUrl: "https://www.afwt.ca",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2026-08-20", end: "2026-08-23" },
  },
  {
    name: "The Lagos Bridal Show",
    kind: "runway show",
    city: "Lagos",
    region: "Lagos",
    country: "Nigeria",
    month: 9,
    linkUrl: "https://www.thelagosbridalshow.com",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2026-09-24", end: "2026-09-25" },
  },
  {
    name: "Lagos Fashion Week",
    kind: "fashion week",
    city: "Lagos",
    region: "Lagos",
    country: "Nigeria",
    month: 10,
    linkUrl: "https://lagosfashionweek.ng",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2026-10-28", end: "2026-11-01" },
  },
  {
    name: "Nigeria Fashion Week",
    kind: "fashion week",
    city: "Abuja",
    region: "FCT",
    country: "Nigeria",
    month: 10,
    linkUrl: "https://nigeriafashionweek.ng",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2026-10-02", end: "2026-10-04" },
  },
  {
    name: "Fashion Fables Runway Africa",
    kind: "runway show",
    city: "Abuja",
    region: "FCT",
    country: "Nigeria",
    month: 10,
    linkUrl: "https://fashionfablesrunwayafrica.com",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2026-10-18", end: "2026-10-18" },
  },
  {
    name: "South African Fashion Week",
    kind: "fashion week",
    city: "Johannesburg",
    region: "Gauteng",
    country: "South Africa",
    month: 10,
    linkUrl: "https://www.safashionweek.co.za",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2026-10", end: "2026-10" },
  },
  {
    name: "GTCO Fashion Weekend",
    kind: "other",
    city: "Lagos",
    region: "Lagos",
    country: "Nigeria",
    month: 11,
    linkUrl: "https://fashioncollective.gtcoplc.com/",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2026-11-07", end: "2026-11-08" },
  },
  {
    name: "Runway Coterie",
    kind: "designer showcase",
    city: "Lagos",
    region: "Lagos",
    country: "Nigeria",
    month: 11,
    linkUrl: "https://ewafrica.com",
    linkLabel: "Event Page",
    next: null,
    latest: { start: "2026-11-19", end: "2026-11-19" },
  },
  {
    name: "AFFEST",
    kind: "festival with fashion parade",
    city: "Kaduna",
    region: "Kaduna",
    country: "Nigeria",
    month: 11,
    linkUrl: "https://www.affest.com.ng",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2026-11-06", end: "2026-11-07" },
  },
  {
    name: "KAFART",
    kind: "designer showcase",
    city: "Kaduna",
    region: "Kaduna",
    country: "Nigeria",
    month: 11,
    linkUrl: "https://kafartng.org",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2026-11-19", end: "2026-11-22" },
  },
  {
    name: "Soweto Fashion Week",
    kind: "fashion week",
    city: "Soweto",
    region: "Gauteng",
    country: "South Africa",
    month: 11,
    linkUrl: "https://www.sowetofashionweek.co.za",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2026-11-05", end: "2026-11-07" },
  },
  {
    name: "Africa Fashion Week Nigeria",
    kind: "fashion week",
    city: "Lagos",
    region: "Lagos",
    country: "Nigeria",
    month: 12,
    linkUrl: "https://www.africafashionweeknigeria.com",
    linkLabel: "Organiser Site",
    next: { start: "2026-12-12", end: "2026-12-13" },
    latest: null,
  },
  {
    name: "Edo Carnival",
    kind: "festival with fashion parade",
    city: "Benin City",
    region: "Edo",
    country: "Nigeria",
    month: 12,
    linkUrl: "https://edocarnival.com/",
    linkLabel: "Organiser Site",
    next: { start: "2026-12-13", end: "2026-12-26" },
    latest: null,
  },
  {
    name: "Dakar Fashion Week",
    kind: "fashion week",
    city: "Dakar",
    region: "Dakar",
    country: "Senegal",
    month: 12,
    linkUrl: "https://dakarfashionweek.com",
    linkLabel: "Organiser Site",
    next: { start: "2026-12-01", end: "2026-12-06" },
    latest: null,
  },
  {
    name: "Accra Fashion Week",
    kind: "fashion week",
    city: "Accra",
    region: "Greater Accra",
    country: "Ghana",
    month: 12,
    linkUrl: "https://www.accrafashionweek.org",
    linkLabel: "Organiser Site",
    next: null,
    latest: { start: "2025-12-16", end: "2025-12-21" },
  },
  {
    name: "African Fashion Week Miami",
    kind: "runway show",
    city: "North Miami",
    region: "Florida",
    country: "United States",
    month: 12,
    linkUrl: "https://afrikin.org/afrikin-fashion.html",
    linkLabel: "Organiser Site",
    next: { start: "2026-12-06", end: "2026-12-06" },
    latest: null,
  },
];

export interface MonthGroup {
  month: EventMonth;
  name: (typeof MONTH_NAMES)[number];
  events: FashionEvent[];
}

export function eventLocation(event: FashionEvent): string {
  return event.country === "Nigeria"
    ? event.city
    : `${event.city}, ${event.country}`;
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

/** Asset name of an event's picture: public/landing/fashion-weeks/<slug>.webp. */
export function eventSlug(name: string): string {
  return name
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-|-$/g, "");
}

/** Slideshow order: typical months counted from today's month, rows keeping array order. */
export function slideshowEvents(
  today: string,
  events: readonly FashionEvent[] = FASHION_EVENTS,
): FashionEvent[] {
  return groupByMonth(events, monthOf(today)).flatMap((group) => group.events);
}

/** Neutral walker grade: the filter list every grade shares, so grades blend when the event changes. */
export const NEUTRAL_GRADE = "brightness(1.00) saturate(1.00) sepia(0.00)";

/** Per-event walker grade (brightness, saturation, warmth) read from each picture's floor and overall colour, so her light sits in the venue. */
export const WALKER_GRADES: Readonly<Record<string, string>> = {
  egbaliganza: "brightness(0.89) saturate(0.94) sepia(0.01)",
  "woven-threads": "brightness(0.91) saturate(1.00) sepia(0.04)",
  "ibadan-urban-fashion-week": "brightness(1.00) saturate(0.94) sepia(0.00)",
  "the-week-of-fashion-south-africa":
    "brightness(0.90) saturate(0.94) sepia(0.00)",
  "epic-fashion-week": "brightness(1.02) saturate(0.94) sepia(0.02)",
  "uyo-fashion-week": "brightness(0.99) saturate(0.94) sepia(0.02)",
  mafest: "brightness(1.03) saturate(1.00) sepia(0.04)",
  "coal-city-fashion-experience": "brightness(1.05) saturate(1.00) sepia(0.06)",
  "africa-fashion-up": "brightness(1.03) saturate(1.00) sepia(0.06)",
  "africa-fashion-week-london": "brightness(0.91) saturate(0.94) sepia(0.03)",
  "african-fashion-week-toronto": "brightness(1.01) saturate(1.00) sepia(0.06)",
  "the-lagos-bridal-show": "brightness(1.06) saturate(1.00) sepia(0.05)",
  "lagos-fashion-week": "brightness(1.04) saturate(1.00) sepia(0.05)",
  "nigeria-fashion-week": "brightness(0.96) saturate(1.00) sepia(0.18)",
  "fashion-fables-runway-africa": "brightness(0.92) saturate(0.94) sepia(0.02)",
  "south-african-fashion-week": "brightness(0.97) saturate(1.00) sepia(0.05)",
  "gtco-fashion-weekend": "brightness(1.06) saturate(0.94) sepia(0.00)",
  "runway-coterie": "brightness(1.01) saturate(1.00) sepia(0.07)",
  affest: "brightness(1.04) saturate(1.00) sepia(0.06)",
  kafart: "brightness(1.06) saturate(1.00) sepia(0.05)",
  "soweto-fashion-week": "brightness(0.88) saturate(1.00) sepia(0.05)",
  "africa-fashion-week-nigeria": "brightness(1.06) saturate(0.94) sepia(0.02)",
  "edo-carnival": "brightness(0.96) saturate(1.00) sepia(0.14)",
  "dakar-fashion-week": "brightness(0.99) saturate(1.00) sepia(0.11)",
  "accra-fashion-week": "brightness(1.06) saturate(0.94) sepia(0.01)",
  "african-fashion-week-miami": "brightness(1.04) saturate(0.94) sepia(0.00)",
};

export function walkerGrade(name: string): string {
  return WALKER_GRADES[eventSlug(name)] ?? NEUTRAL_GRADE;
}

/** Where the walker stands in each picture: the runway axis at her feet, in percent of the picture width, and the floor luminance (0 to 255) there. */
export interface WalkerAnchor {
  x: number;
  floorLuma: number;
}

/** Per-event walker anchor (v2/walker-anchor.json), so she stands on each runway's own axis and her shadow reads on that floor. */
export const WALKER_ANCHORS: Readonly<Record<string, WalkerAnchor>> = {
  egbaliganza: { x: 54.9, floorLuma: 33 },
  "woven-threads": { x: 54.8, floorLuma: 42 },
  "ibadan-urban-fashion-week": { x: 49.9, floorLuma: 117 },
  "the-week-of-fashion-south-africa": { x: 52.3, floorLuma: 41 },
  "epic-fashion-week": { x: 51.3, floorLuma: 18 },
  "uyo-fashion-week": { x: 52.6, floorLuma: 58 },
  mafest: { x: 51.6, floorLuma: 155 },
  "coal-city-fashion-experience": { x: 49.0, floorLuma: 178 },
  "africa-fashion-up": { x: 47.2, floorLuma: 63 },
  "africa-fashion-week-london": { x: 56.5, floorLuma: 120 },
  "african-fashion-week-toronto": { x: 49.3, floorLuma: 92 },
  "the-lagos-bridal-show": { x: 50.1, floorLuma: 139 },
  "lagos-fashion-week": { x: 50.7, floorLuma: 74 },
  "nigeria-fashion-week": { x: 48.7, floorLuma: 170 },
  "fashion-fables-runway-africa": { x: 46.5, floorLuma: 59 },
  "south-african-fashion-week": { x: 49.1, floorLuma: 125 },
  "gtco-fashion-weekend": { x: 52.7, floorLuma: 153 },
  "runway-coterie": { x: 55.9, floorLuma: 220 },
  affest: { x: 49.5, floorLuma: 73 },
  kafart: { x: 43.8, floorLuma: 158 },
  "soweto-fashion-week": { x: 50.4, floorLuma: 32 },
  "africa-fashion-week-nigeria": { x: 44.0, floorLuma: 87 },
  "edo-carnival": { x: 47.2, floorLuma: 109 },
  "dakar-fashion-week": { x: 48.2, floorLuma: 128 },
  "accra-fashion-week": { x: 56.8, floorLuma: 112 },
  "african-fashion-week-miami": { x: 50.5, floorLuma: 105 },
};

/** Fallback anchor: the picture's centre line on a mid-grey floor. */
export const NEUTRAL_ANCHOR: WalkerAnchor = { x: 50, floorLuma: 128 };

export function walkerAnchor(name: string): WalkerAnchor {
  return WALKER_ANCHORS[eventSlug(name)] ?? NEUTRAL_ANCHOR;
}

export const SHADOW_OPACITY_DARK = 0.62;
export const SHADOW_OPACITY_LIGHT = 0.16;

/** Ground shadow opacity for a floor: strongest on a dark floor, where a faint shadow vanishes, and gentle on a light one. */
export function shadowOpacity(floorLuma: number): number {
  const t = Math.min(255, Math.max(0, floorLuma)) / 255;
  return (
    Math.round(
      (SHADOW_OPACITY_DARK - (SHADOW_OPACITY_DARK - SHADOW_OPACITY_LIGHT) * t) *
        1000,
    ) / 1000
  );
}

/** Walker position at scroll position `t` (in slides): the neighbouring anchors blend while their pictures cross-fade, so she never jumps. */
export function blendAnchors(
  t: number,
  anchors: readonly WalkerAnchor[],
): WalkerAnchor {
  if (anchors.length === 0) return NEUTRAL_ANCHOR;
  if (anchors.length === 1) return anchors[0];
  const from = Math.min(Math.max(Math.floor(t), 0), anchors.length - 2);
  const frac = Math.min(1, Math.max(0, t - from));
  const weight = Math.min(1, Math.max(0, (frac - 0.35) / 0.3));
  const a = anchors[from];
  const b = anchors[from + 1];
  return {
    x: a.x + (b.x - a.x) * weight,
    floorLuma: a.floorLuma + (b.floorLuma - a.floorLuma) * weight,
  };
}
