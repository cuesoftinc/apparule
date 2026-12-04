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

export type Rgb = readonly [number, number, number];

/** CSS filter inputs that sit the walker's tone in a venue. */
export interface WalkerGrade {
  brightness: number;
  contrast: number;
  saturate: number;
  sepia: number;
}

/** Key light on the walker: `angle` is the direction the light comes from in degrees clockwise from the top (270 is the left), `strength` 0 to 1, `warm` the lit colour, `shade` the colour of the unlit side. */
export interface WalkerLight {
  angle: number;
  strength: number;
  warm: Rgb;
  shade: Rgb;
}

/** Edge light on the side(s) of the walker that face the light, for night and dusk scenes. */
export interface WalkerRim {
  color: Rgb;
  strength: number;
  sides: "left" | "right" | "both";
}

/** How one venue lights the walker: tone, key light, optional rim, and how glossy its runway is (0 matte, 1 mirror). */
export interface WalkerLook {
  grade: WalkerGrade;
  light: WalkerLight;
  rim: WalkerRim | null;
  gloss: number;
}

function look(
  grade: [number, number, number, number],
  light: [number, number, Rgb, Rgb],
  rim: [Rgb, number, WalkerRim["sides"]] | null = null,
  gloss = 0,
): WalkerLook {
  return {
    grade: {
      brightness: grade[0],
      contrast: grade[1],
      saturate: grade[2],
      sepia: grade[3],
    },
    light: {
      angle: light[0],
      strength: light[1],
      warm: light[2],
      shade: light[3],
    },
    rim: rim ? { color: rim[0], strength: rim[1], sides: rim[2] } : null,
    gloss,
  };
}

/** Neutral walker look: no grade, no key light, no rim, matte floor. */
export const NEUTRAL_LOOK: WalkerLook = look(
  [1, 1, 1, 0],
  [0, 0, [255, 255, 255], [0, 0, 0]],
);

/** Per-event look, read by eye from each picture's light direction, floor and colour (brightness, contrast, saturation, warmth; key light; rim; gloss), so she reads as lit by the venue. */
export const WALKER_LOOKS: Readonly<Record<string, WalkerLook>> = {
  egbaliganza: look(
    [0.89, 1.04, 0.94, 0.01],
    [285, 0.16, [255, 206, 150], [34, 22, 14]],
    null,
    0.3,
  ),
  "woven-threads": look(
    [0.91, 0.98, 1.0, 0.04],
    [280, 0.12, [255, 222, 170], [46, 28, 16]],
  ),
  "ibadan-urban-fashion-week": look(
    [1.0, 1.02, 0.94, 0.0],
    [270, 0.14, [255, 196, 140], [40, 24, 22]],
  ),
  "the-week-of-fashion-south-africa": look(
    [0.9, 1.04, 0.94, 0.0],
    [300, 0.1, [230, 235, 240], [14, 20, 24]],
  ),
  "epic-fashion-week": look(
    [1.02, 1.07, 0.94, 0.02],
    [0, 0.2, [255, 244, 225], [8, 10, 14]],
    [[255, 240, 214], 0.3, "both"],
    0.6,
  ),
  "uyo-fashion-week": look(
    [0.99, 1.04, 0.94, 0.02],
    [0, 0.12, [255, 208, 140], [28, 16, 8]],
  ),
  mafest: look(
    [1.03, 1.03, 1.0, 0.04],
    [0, 0.08, [200, 215, 255], [14, 16, 30]],
  ),
  "coal-city-fashion-experience": look(
    [1.05, 0.97, 1.0, 0.06],
    [0, 0.08, [255, 246, 230], [16, 24, 12]],
  ),
  "africa-fashion-up": look(
    [1.03, 1.03, 1.0, 0.06],
    [270, 0.12, [235, 240, 225], [16, 18, 16]],
  ),
  "africa-fashion-week-london": look(
    [0.91, 0.98, 0.94, 0.03],
    [275, 0.1, [255, 236, 205], [36, 26, 16]],
  ),
  "african-fashion-week-toronto": look(
    [1.01, 1.0, 1.0, 0.06],
    [270, 0.12, [255, 232, 200], [28, 28, 26]],
  ),
  "the-lagos-bridal-show": look(
    [1.06, 0.98, 1.0, 0.05],
    [0, 0.1, [255, 226, 185], [40, 26, 22]],
  ),
  "lagos-fashion-week": look(
    [1.04, 1.02, 1.0, 0.05],
    [0, 0.1, [240, 246, 255], [14, 20, 22]],
  ),
  "nigeria-fashion-week": look(
    [0.96, 0.96, 1.0, 0.18],
    [270, 0.09, [255, 240, 215], [40, 34, 28]],
  ),
  "fashion-fables-runway-africa": look(
    [0.92, 1.06, 0.94, 0.02],
    [0, 0.08, [255, 190, 110], [10, 10, 16]],
    [[255, 184, 96], 0.32, "both"],
    0.45,
  ),
  "south-african-fashion-week": look(
    [0.97, 1.0, 1.0, 0.05],
    [45, 0.1, [255, 226, 185], [34, 22, 12]],
  ),
  "gtco-fashion-weekend": look(
    [1.06, 1.02, 0.94, 0.0],
    [270, 0.1, [255, 236, 205], [24, 24, 20]],
  ),
  "runway-coterie": look(
    [1.01, 1.06, 1.0, 0.07],
    [0, 0.18, [255, 248, 235], [8, 8, 10]],
    [[255, 250, 238], 0.3, "both"],
    0.55,
  ),
  affest: look(
    [1.04, 1.05, 1.0, 0.06],
    [0, 0.06, [255, 170, 150], [26, 12, 22]],
    [[255, 150, 130], 0.34, "both"],
  ),
  kafart: look(
    [1.06, 0.98, 1.0, 0.05],
    [60, 0.14, [255, 222, 168], [40, 26, 16]],
  ),
  "soweto-fashion-week": look(
    [0.88, 1.06, 1.0, 0.05],
    [0, 0.12, [255, 214, 170], [18, 10, 8]],
    [[255, 196, 140], 0.3, "both"],
    0.6,
  ),
  "africa-fashion-week-nigeria": look(
    [1.06, 0.97, 0.94, 0.02],
    [0, 0.12, [255, 214, 160], [30, 24, 18]],
  ),
  "edo-carnival": look(
    [0.96, 1.04, 1.0, 0.14],
    [270, 0.16, [255, 176, 120], [44, 16, 10]],
  ),
  "dakar-fashion-week": look(
    [0.99, 1.0, 1.0, 0.11],
    [0, 0.1, [255, 200, 120], [34, 24, 14]],
  ),
  "accra-fashion-week": look(
    [1.06, 1.03, 0.94, 0.01],
    [80, 0.14, [255, 236, 205], [30, 20, 14]],
  ),
  "african-fashion-week-miami": look(
    [1.04, 1.01, 0.94, 0.0],
    [285, 0.12, [255, 222, 180], [24, 24, 20]],
  ),
};

export function walkerLook(name: string): WalkerLook {
  return WALKER_LOOKS[eventSlug(name)] ?? NEUTRAL_LOOK;
}

function gradeFilter(grade: WalkerGrade): string {
  return `brightness(${grade.brightness.toFixed(2)}) contrast(${grade.contrast.toFixed(2)}) saturate(${grade.saturate.toFixed(2)}) sepia(${grade.sepia.toFixed(2)})`;
}

/** Neutral walker grade: the filter list every grade shares, so grades blend when the event changes. */
export const NEUTRAL_GRADE = gradeFilter(NEUTRAL_LOOK.grade);

/** Per-event walker grade as one CSS filter list. */
export const WALKER_GRADES: Readonly<Record<string, string>> =
  Object.fromEntries(
    Object.entries(WALKER_LOOKS).map(([slug, value]) => [
      slug,
      gradeFilter(value.grade),
    ]),
  );

export function walkerGrade(name: string): string {
  return WALKER_GRADES[eventSlug(name)] ?? NEUTRAL_GRADE;
}

/** Where the walker stands in each picture: the runway axis at her feet and the line of her feet, both in percent of the picture (width and height), and the floor luminance (0 to 255) there. */
export interface WalkerAnchor {
  x: number;
  feetY: number;
  floorLuma: number;
}

/** Feet line when a runway runs off the bottom of the picture. */
export const DEFAULT_FEET_Y = 88;

/** Per-event walker anchor: axis and floor luminance from the stills' measured runway, feet line read by eye on an overlay of each 16:9 still, so she stands on each runway's own axis and surface and her shadow reads on that floor. */
export const WALKER_ANCHORS: Readonly<Record<string, WalkerAnchor>> = {
  egbaliganza: { x: 49.3, feetY: 88, floorLuma: 161 },
  "woven-threads": { x: 51.3, feetY: 88, floorLuma: 168 },
  "ibadan-urban-fashion-week": { x: 49.9, feetY: 88, floorLuma: 114 },
  "the-week-of-fashion-south-africa": { x: 49.9, feetY: 88, floorLuma: 89 },
  "epic-fashion-week": { x: 49.8, feetY: 88, floorLuma: 183 },
  "uyo-fashion-week": { x: 50.0, feetY: 88, floorLuma: 200 },
  mafest: { x: 51.7, feetY: 88, floorLuma: 128 },
  "coal-city-fashion-experience": { x: 49.8, feetY: 88, floorLuma: 197 },
  "africa-fashion-up": { x: 51.7, feetY: 87.5, floorLuma: 98 },
  "africa-fashion-week-london": { x: 49.9, feetY: 88, floorLuma: 39 },
  "african-fashion-week-toronto": { x: 54.9, feetY: 86, floorLuma: 142 },
  "the-lagos-bridal-show": { x: 49.0, feetY: 88, floorLuma: 154 },
  "lagos-fashion-week": { x: 48.2, feetY: 88, floorLuma: 171 },
  "nigeria-fashion-week": { x: 49.4, feetY: 88, floorLuma: 85 },
  "fashion-fables-runway-africa": { x: 58.9, feetY: 88, floorLuma: 67 },
  "south-african-fashion-week": { x: 54.8, feetY: 88, floorLuma: 87 },
  "gtco-fashion-weekend": { x: 56.7, feetY: 88, floorLuma: 127 },
  "runway-coterie": { x: 50.1, feetY: 88, floorLuma: 170 },
  affest: { x: 50.8, feetY: 88, floorLuma: 72 },
  kafart: { x: 53.0, feetY: 88, floorLuma: 208 },
  "soweto-fashion-week": { x: 53.1, feetY: 87.5, floorLuma: 35 },
  "africa-fashion-week-nigeria": { x: 54.3, feetY: 88, floorLuma: 65 },
  "edo-carnival": { x: 50.5, feetY: 87, floorLuma: 149 },
  "dakar-fashion-week": { x: 50.0, feetY: 88, floorLuma: 156 },
  "accra-fashion-week": { x: 50.8, feetY: 86.5, floorLuma: 207 },
  "african-fashion-week-miami": { x: 48.4, feetY: 88, floorLuma: 71 },
};

/** Fallback anchor: the picture's centre line, the default feet line, a mid-grey floor. */
export const NEUTRAL_ANCHOR: WalkerAnchor = {
  x: 50,
  feetY: DEFAULT_FEET_Y,
  floorLuma: 128,
};

export function walkerAnchor(name: string): WalkerAnchor {
  return WALKER_ANCHORS[eventSlug(name)] ?? NEUTRAL_ANCHOR;
}

export const SHADOW_OPACITY_DARK = 0.66;
export const SHADOW_OPACITY_LIGHT = 0.36;

/** Ground shadow opacity for a floor: strongest on a dark floor, where a faint shadow vanishes, and never below 0.36 so it still reads on a pale one. */
export function shadowOpacity(floorLuma: number): number {
  const t = Math.min(255, Math.max(0, floorLuma)) / 255;
  return (
    Math.round(
      (SHADOW_OPACITY_DARK - (SHADOW_OPACITY_DARK - SHADOW_OPACITY_LIGHT) * t) *
        1000,
    ) / 1000
  );
}

/** Scroll position inside a slide (0 to 1) at which a cross-fade starts and how long it lasts: the picture changes in this short window and holds either side of it. */
export const CROSSFADE_START = 0.42;
export const CROSSFADE_SPAN = 0.16;

/** Cross-fade progress (0 to 1, eased) for the fraction `frac` of the way from one slide to the next. */
export function crossfade(frac: number): number {
  const u = Math.min(1, Math.max(0, (frac - CROSSFADE_START) / CROSSFADE_SPAN));
  return u * u * (3 - 2 * u);
}

/** Pair of neighbouring slides at scroll position `t` (in slides) and how far the second has taken over. */
export function crossfadePair(
  t: number,
  count: number,
): { from: number; to: number; weight: number } {
  const from = Math.min(Math.max(Math.floor(t), 0), Math.max(count - 2, 0));
  const to = Math.min(from + 1, count - 1);
  return { from, to, weight: crossfade(t - from) };
}

/** Walker position at scroll position `t` (in slides): the neighbouring anchors blend while their pictures cross-fade, so she never jumps. */
export function blendAnchors(
  t: number,
  anchors: readonly WalkerAnchor[],
): WalkerAnchor {
  if (anchors.length === 0) return NEUTRAL_ANCHOR;
  if (anchors.length === 1) return anchors[0];
  const { from, to, weight } = crossfadePair(t, anchors.length);
  const a = anchors[from];
  const b = anchors[to];
  return {
    x: a.x + (b.x - a.x) * weight,
    feetY: a.feetY + (b.feetY - a.feetY) * weight,
    floorLuma: a.floorLuma + (b.floorLuma - a.floorLuma) * weight,
  };
}
