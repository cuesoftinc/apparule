// Fashion Weeks and Runways calendar rows, from the 4 Dec 2026 events catalogue; organiser pages only.
export type FashionEventKind =
  | "fashion week"
  | "accelerator"
  | "craft platform"
  | "consumer fair"
  | "trade fair";

export type EventMonth = 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12;

export interface FashionEvent {
  name: string;
  city: string;
  /** Nigerian state or territory; null outside Nigeria. */
  state: string | null;
  countryCode: "NG" | "GB";
  /** Typical month of the yearly edition. */
  month: EventMonth;
  /** Dates of the latest confirmed edition; null when none is confirmed. */
  editionLabel: string | null;
  organiserUrl: string;
  kind: FashionEventKind;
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

export const ALL_MONTHS: readonly EventMonth[] = [
  1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12,
];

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

// Array order is display order inside a month and inside the featured strip.
export const FASHION_EVENTS: readonly FashionEvent[] = [
  {
    name: "Lagos Fashion Week",
    city: "Lagos",
    state: "Lagos",
    countryCode: "NG",
    month: 10,
    editionLabel: "28 Oct to 1 Nov 2026",
    organiserUrl: "https://lagosfashionweek.ng",
    kind: "fashion week",
    featured: true,
  },
  {
    name: "Green Access",
    city: "Lagos",
    state: "Lagos",
    countryCode: "NG",
    month: 10,
    editionLabel: "2026",
    organiserUrl: "https://lagosfashionweek.ng/greenaccess",
    kind: "accelerator",
    featured: false,
  },
  {
    name: "Nigeria Fashion Week",
    city: "Abuja",
    state: "Federal Capital Territory",
    countryCode: "NG",
    month: 10,
    editionLabel: "2 to 4 Oct 2026",
    organiserUrl: "https://nigeriafashionweek.ng",
    kind: "fashion week",
    featured: true,
  },
  {
    name: "GTCO Fashion Weekend",
    city: "Lagos",
    state: "Lagos",
    countryCode: "NG",
    month: 11,
    editionLabel: "7 to 8 Nov 2026",
    organiserUrl: "https://fashioncollective.gtcoplc.com",
    kind: "consumer fair",
    featured: true,
  },
  {
    name: "Africa Fashion Week Nigeria",
    city: "Lagos",
    state: "Lagos",
    countryCode: "NG",
    month: 12,
    editionLabel: "20 to 21 Dec 2025",
    organiserUrl: "https://www.africafashionweeknigeria.com",
    kind: "fashion week",
    featured: true,
  },
  {
    name: "Uyo Fashion Week",
    city: "Uyo",
    state: "Akwa Ibom",
    countryCode: "NG",
    month: 5,
    editionLabel: "May 2026",
    organiserUrl: "https://www.uyofashionweek.com",
    kind: "fashion week",
    featured: true,
  },
  {
    name: "Port Harcourt Fashion Week",
    city: "Port Harcourt",
    state: "Rivers",
    countryCode: "NG",
    month: 11,
    editionLabel: "14 to 15 Nov 2025",
    organiserUrl: "https://www.portharcourtfashionweek.com",
    kind: "fashion week",
    featured: true,
  },
  {
    name: "Africa Fashion Week London",
    city: "London",
    state: null,
    countryCode: "GB",
    month: 8,
    editionLabel: "17 to 23 Aug 2026",
    organiserUrl: "https://www.africafashionweeklondonuk.com",
    kind: "fashion week",
    featured: true,
  },
  {
    name: "Woven Threads",
    city: "Lagos",
    state: "Lagos",
    countryCode: "NG",
    month: 4,
    editionLabel: "9 to 12 Apr 2026",
    organiserUrl: "https://lagosfashionweek.ng/woven-threads-vii",
    kind: "craft platform",
    featured: false,
  },
  {
    name: "Source Textile and Apparel West Africa",
    city: "Lagos",
    state: "Lagos",
    countryCode: "NG",
    month: 8,
    editionLabel: null,
    organiserUrl: "https://sourcetextileapparel.com",
    kind: "trade fair",
    featured: false,
  },
  {
    name: "NigeriaTex",
    city: "Lagos",
    state: "Lagos",
    countryCode: "NG",
    month: 11,
    editionLabel: null,
    organiserUrl: "https://www.nigeriatex.com",
    kind: "trade fair",
    featured: false,
  },
];

export interface MonthGroup {
  month: EventMonth;
  name: (typeof MONTH_NAMES)[number];
  events: FashionEvent[];
}

/** Runway-facing events show in the collapsed calendar; trade fairs join on expand. */
export function isPreviewEvent(event: FashionEvent): boolean {
  return event.kind !== "trade fair";
}

export function featuredEvents(
  events: readonly FashionEvent[] = FASHION_EVENTS,
): FashionEvent[] {
  return events.filter((event) => event.featured);
}

export function eventLocation(event: FashionEvent): string {
  return event.countryCode === "NG" ? event.city : `${event.city}, UK`;
}

export function eventDateLine(event: FashionEvent): string {
  return event.editionLabel
    ? `Latest edition ${event.editionLabel}`
    : `Typically ${MONTH_ABBREVIATIONS[event.month - 1]}`;
}

/** Months with at least one event, January first; rows keep array order. */
export function groupByMonth(events: readonly FashionEvent[]): MonthGroup[] {
  return ALL_MONTHS.flatMap((month) => {
    const inMonth = events.filter((event) => event.month === month);
    return inMonth.length > 0
      ? [{ month, name: MONTH_NAMES[month - 1], events: inMonth }]
      : [];
  });
}
