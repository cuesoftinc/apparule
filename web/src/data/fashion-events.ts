// Fashion Weeks and Runways rows: a typed copy of research/fashion-events.json (4 Dec 2026).
export type FashionEventKind =
  | "fashion week"
  | "festival with fashion parade"
  | "designer showcase"
  | "runway show"
  | "other";

export type LinkLabel = "Organiser Site" | "Organiser Profile" | "Event Page";

export type EventMonth = 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12;

export interface FashionEvent {
  /** Short public name, shown as the heading. */
  name: string;
  /** Long form used only as the link's accessible label. */
  accessibleName?: string;
  kind: FashionEventKind;
  city: string;
  region: string;
  country: string;
  /** Typical month of the yearly edition. */
  month: EventMonth;
  linkUrl: string;
  linkLabel: LinkLabel;
  /** The one date line, shown verbatim. */
  dateLine: string;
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
    dateLine: "Latest edition 28 Mar 2026",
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
    dateLine: "Latest edition 9 to 12 Apr 2026",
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
    dateLine: "Latest edition Apr 2025",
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
    dateLine: "Next edition 21 to 24 Apr 2027",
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
    dateLine: "Latest edition 23 to 24 May 2026",
    featured: true,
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
    dateLine: "Latest edition May 2026",
    featured: true,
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
    dateLine: "Typically June",
    featured: false,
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
    dateLine: "Latest edition 26 Jun 2026",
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
    dateLine: "Latest edition 17 to 23 Aug 2026",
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
    dateLine: "Latest edition 20 to 23 Aug 2026",
    featured: false,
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
    dateLine: "Latest edition 24 to 25 Sep 2026",
    featured: false,
  },
  {
    name: "MAFEST",
    accessibleName: "Meet Africa Fashion Festival (MAFEST)",
    kind: "festival with fashion parade",
    city: "Abuja",
    region: "FCT",
    country: "Nigeria",
    month: 9,
    linkUrl: "https://meetafricafashionfestival.com/",
    linkLabel: "Organiser Site",
    dateLine: "Next edition Sep 2027",
    featured: false,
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
    dateLine: "Latest edition 28 Oct to 1 Nov 2026",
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
    dateLine: "Latest edition 2 to 4 Oct 2026",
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
    dateLine: "Latest edition 18 Oct 2026",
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
    dateLine: "Latest edition Oct 2026",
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
    dateLine: "Latest edition 7 to 8 Nov 2026",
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
    dateLine: "Latest edition 19 Nov 2026",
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
    dateLine: "Latest edition 6 to 7 Nov 2026",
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
    dateLine: "Latest edition 19 to 22 Nov 2026",
    featured: false,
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
    dateLine: "Latest edition 5 to 7 Nov 2026",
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
    dateLine: "Next edition 12 to 13 Dec 2026",
    featured: true,
  },
  {
    name: "Carnival Calabar",
    kind: "festival with fashion parade",
    city: "Calabar",
    region: "Cross River",
    country: "Nigeria",
    month: 12,
    linkUrl: "https://carnival.crossriverstate.gov.ng/",
    linkLabel: "Event Page",
    dateLine: "Next edition 26 to 30 Dec 2026",
    featured: false,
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
    dateLine: "Next edition 13 to 26 Dec 2026",
    featured: false,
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
    dateLine: "Next edition 1 to 6 Dec 2026",
    featured: false,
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
    dateLine: "Latest edition 16 to 21 Dec 2025",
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
    dateLine: "Next edition 6 Dec 2026",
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

/** Month of a date, 1 to 12. */
export function monthOf(date: Date): EventMonth {
  return (date.getMonth() + 1) as EventMonth;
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
