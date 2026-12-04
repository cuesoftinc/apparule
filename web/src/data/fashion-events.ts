// Fashion Weeks and Runways calendar rows, from the 4 Dec 2026 events catalogue; organiser pages only.
export type FashionEventKind =
  | "fashion week"
  | "festival with fashion parade"
  | "designer showcase"
  | "runway show"
  | "other";

export type OrganiserLinkKind = "official site" | "official social profile";

export type EventMonth = 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12;

export interface FashionEvent {
  name: string;
  kind: FashionEventKind;
  city: string;
  state: string;
  /** Typical month of the yearly edition. */
  month: EventMonth;
  url: string;
  urlKind: OrganiserLinkKind;
  /** Dates seen on the organiser page or profile, or on two independent sources; empty when unconfirmed. */
  latest: string;
  /** Next edition as the organiser page states it; empty otherwise. */
  next: string;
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

// Array order is display order inside a month.
export const FASHION_EVENTS: readonly FashionEvent[] = [
  {
    name: "Lagos Fashion Week",
    kind: "fashion week",
    city: "Lagos",
    state: "Lagos",
    month: 10,
    url: "https://lagosfashionweek.ng",
    urlKind: "official site",
    latest: "28 Oct to 1 Nov 2026",
    next: "",
  },
  {
    name: "Green Access (LagosFW accelerator)",
    kind: "other",
    city: "Lagos",
    state: "Lagos",
    month: 10,
    url: "https://lagosfashionweek.ng/greenaccess",
    urlKind: "official site",
    latest: "",
    next: "",
  },
  {
    name: "Woven Threads (LagosFW programme)",
    kind: "other",
    city: "Lagos",
    state: "Lagos",
    month: 4,
    url: "https://lagosfashionweek.ng/woven-threads-vii",
    urlKind: "official site",
    latest: "9 to 12 Apr 2026 (Woven Threads VII, CRAFTED)",
    next: "",
  },
  {
    name: "GTCO Fashion Weekend (GTCO Fashion Collective)",
    kind: "other",
    city: "Lagos",
    state: "Lagos",
    month: 11,
    url: "https://fashioncollective.gtcoplc.com/",
    urlKind: "official site",
    latest: "7 to 8 Nov 2026",
    next: "",
  },
  {
    name: "Africa Fashion Week Nigeria (AFWN)",
    kind: "fashion week",
    city: "Lagos",
    state: "Lagos",
    month: 12,
    url: "https://www.africafashionweeknigeria.com",
    urlKind: "official site",
    latest: "20 to 21 Dec 2025",
    next: "12 to 13 Dec 2026",
  },
  {
    name: "Epic Fashion Week (formerly Epic Show)",
    kind: "fashion week",
    city: "Lagos",
    state: "Lagos",
    month: 5,
    url: "https://fashionsfinestafrica.com",
    urlKind: "official site",
    latest: "23 to 24 May 2026",
    next: "",
  },
  {
    name: "Runway Coterie at Entertainment Week Africa",
    kind: "designer showcase",
    city: "Lagos",
    state: "Lagos",
    month: 11,
    url: "https://ewafrica.com",
    urlKind: "official site",
    latest: "19 Nov 2026 (within EWA 17 to 22 Nov 2026)",
    next: "EWA 9 to 14 Nov 2027 (Coterie date not set)",
  },
  {
    name: "The Lagos Bridal Show",
    kind: "runway show",
    city: "Lagos",
    state: "Lagos",
    month: 9,
    url: "https://www.thelagosbridalshow.com",
    urlKind: "official site",
    latest: "24 to 25 Sep 2026 (inaugural)",
    next: "",
  },
  {
    name: "Nigeria Fashion Week (with Nigeria Fashion Awards)",
    kind: "fashion week",
    city: "Abuja",
    state: "FCT",
    month: 10,
    url: "https://nigeriafashionweek.ng",
    urlKind: "official site",
    latest: "2 to 4 Oct 2026",
    next: "",
  },
  {
    name: "Arewa Fashion and Food Festival (AFFEST)",
    kind: "festival with fashion parade",
    city: "Kaduna",
    state: "Kaduna",
    month: 11,
    url: "https://www.affest.com.ng",
    urlKind: "official site",
    latest: "6 to 7 Nov 2026",
    next: "",
  },
  {
    name: "KAFART (Kaduna Fashion and Art Festival)",
    kind: "designer showcase",
    city: "Kaduna",
    state: "Kaduna",
    month: 11,
    url: "https://kafartng.org",
    urlKind: "official site",
    latest: "19 to 22 Nov 2026",
    next: "",
  },
  {
    name: "Fashion Fables Runway Africa (FFRA)",
    kind: "runway show",
    city: "Abuja",
    state: "FCT",
    month: 10,
    url: "https://fashionfablesrunwayafrica.com",
    urlKind: "official site",
    latest: "18 Oct 2026",
    next: "",
  },
  {
    name: "Carnival Calabar",
    kind: "festival with fashion parade",
    city: "Calabar",
    state: "Cross River",
    month: 12,
    url: "https://carnival.crossriverstate.gov.ng/",
    urlKind: "official site",
    latest: "26 to 30 Dec 2026 (upcoming)",
    next: "",
  },
  {
    name: "Edo Carnival",
    kind: "festival with fashion parade",
    city: "Benin City",
    state: "Edo",
    month: 12,
    url: "https://edocarnival.com/",
    urlKind: "official site",
    latest: "13 to 26 Dec 2026 (upcoming)",
    next: "",
  },
  {
    name: "Uyo Fashion Week",
    kind: "fashion week",
    city: "Uyo",
    state: "Akwa Ibom",
    month: 5,
    url: "https://www.uyofashionweek.com",
    urlKind: "official site",
    latest: "May 2026 (5th edition, 'The Fusion'; month only, no days given)",
    next: "",
  },
  {
    name: "Meet Africa Fashion Festival (MAFEST)",
    kind: "festival with fashion parade",
    city: "Rotating host (Asaba 2025; Abuja announced for next edition)",
    state: "Delta (2025) / FCT (next)",
    month: 9,
    url: "https://meetafricafashionfestival.com/",
    urlKind: "official site",
    latest: "",
    next: "Sep 2027, Abuja (organiser press release 7 Sep 2026; ticket card on same page says Feb 2027)",
  },
  {
    name: "Coal City Fashion Experience",
    kind: "fashion week",
    city: "Enugu",
    state: "Enugu",
    month: 6,
    url: "https://coalcityfashionexperience.com/",
    urlKind: "official site",
    latest: "2025 (year only; exact dates not published)",
    next: "",
  },
  {
    name: "Ibadan Urban Fashion Weekend (IUFW)",
    kind: "fashion week",
    city: "Ibadan",
    state: "Oyo",
    month: 4,
    url: "https://ibadanurbanfashionweek.com",
    urlKind: "official site",
    latest:
      "2025 (Ibadan Urban Fashion WKND, listed on organiser page; day not shown)",
    next: "2026: a documentary and fashion film with a digital premiere, 'coming soon'; the organiser page states there is no runway show, physical conference or seated audience in 2026",
  },
  {
    name: "Egbaliganza (Lisabi Festival finale)",
    kind: "designer showcase",
    city: "Abeokuta",
    state: "Ogun",
    month: 3,
    url: "https://lisabifestival.com/activities-events/",
    urlKind: "official site",
    latest:
      "28 Mar 2026 (Lisabi Festival grand finale, Ake Palace grounds, Abeokuta)",
    next: "",
  },
  {
    name: "Aso-Ofi International Festival",
    kind: "festival with fashion parade",
    city: "Iseyin",
    state: "Oyo",
    month: 11,
    url: "https://oyostate.gov.ng/",
    urlKind: "official site",
    latest: "24 to 26 Nov 2026 (Iseyin)",
    next: "",
  },
  {
    name: "CANEX WKND (Creative Africa Nexus Weekend)",
    kind: "other",
    city: "Lagos",
    state: "Lagos",
    month: 11,
    url: "https://wknd.canex.africa",
    urlKind: "official site",
    latest:
      "5 to 8 Nov 2026 (Wole Soyinka Centre for Cultural and Creative Arts)",
    next: "",
  },
  {
    name: "Africa Fashion Week London (AFWL)",
    kind: "fashion week",
    city: "London",
    state: "England, UK",
    month: 8,
    url: "https://www.africafashionweeklondonuk.com",
    urlKind: "official site",
    latest:
      "Aug 2026: panel talks Tue 18 Aug, live shows Fri 21 and Sat 22 Aug (full week range 17 to 23 Aug not stated on the site)",
    next: "",
  },
  {
    name: "African Fashion Week Toronto (AFWT)",
    kind: "fashion week",
    city: "Toronto",
    state: "Ontario, Canada",
    month: 8,
    url: "https://www.afwt.ca",
    urlKind: "official site",
    latest: "20 to 23 Aug 2026",
    next: "",
  },
  {
    name: "Africa Fashion Up",
    kind: "runway show",
    city: "Paris",
    state: "Ile-de-France, France",
    month: 6,
    url: "https://africafashionup.com",
    urlKind: "official site",
    latest:
      "26 Jun 2026 (closing show of the sixth edition, Musee du quai Branly, during Paris fashion week)",
    next: "",
  },
  {
    name: "Africa Now pop-up, Galeries Lafayette",
    kind: "other",
    city: "Paris",
    state: "Ile-de-France, France",
    month: 6,
    url: "https://africafashionup.com/pop-up-africa-now-2026/",
    urlKind: "official site",
    latest:
      "17 Jun to 8 Jul 2026 (Galeries Lafayette Paris Haussmann, third floor)",
    next: "",
  },
  {
    name: "Dakar Fashion Week",
    kind: "fashion week",
    city: "Dakar",
    state: "Senegal",
    month: 12,
    url: "https://dakarfashionweek.com",
    urlKind: "official site",
    latest:
      "1 to 6 Dec 2026 (programme: press conference Tue 1 Dec, final show Sat 5 Dec, closing Sun 6 Dec; under way on 4 Dec 2026)",
    next: "",
  },
  {
    name: "Accra Fashion Week",
    kind: "fashion week",
    city: "Accra",
    state: "Greater Accra, Ghana",
    month: 12,
    url: "https://www.accrafashionweek.org",
    urlKind: "official site",
    latest: "16 to 21 Dec 2025 (12th edition)",
    next: "",
  },
  {
    name: "South African Fashion Week (SAFW)",
    kind: "fashion week",
    city: "Johannesburg",
    state: "Gauteng, South Africa",
    month: 10,
    url: "https://www.safashionweek.co.za",
    urlKind: "official site",
    latest: "21 to 25 Oct 2026 (AW27, The Forum, Hyde Park Corner)",
    next: "",
  },
  {
    name: "Soweto Fashion Week",
    kind: "fashion week",
    city: "Soweto",
    state: "Gauteng, South Africa",
    month: 11,
    url: "https://www.sowetofashionweek.co.za",
    urlKind: "official site",
    latest: "5 to 7 Nov 2026 (Spring/Summer edition)",
    next: "",
  },
  {
    name: "The Week of Fashion South Africa (SA Menswear Week)",
    kind: "fashion week",
    city: "Cape Town",
    state: "Western Cape, South Africa",
    month: 4,
    url: "https://www.menswearweek.co.za",
    urlKind: "official site",
    latest: "23 to 25 Apr 2026 (AW26)",
    next: "21 to 24 Apr 2027 (AW27; consumer day 25 Apr) and 12 to 16 Oct 2027",
  },
  {
    name: "African Fashion Week Miami (AfriKin)",
    kind: "runway show",
    city: "North Miami",
    state: "Florida, USA",
    month: 12,
    url: "https://afrikin.org/afrikin-fashion.html",
    urlKind: "official site",
    latest:
      "Sun 6 Dec 2026 (runway, 6 to 9 PM, Maison AfriKin); designer pop-ups 29 Nov to 6 Dec; First Frost salon Sat 5 Dec",
    next: "",
  },
  {
    name: "Noir Fashion Week",
    kind: "fashion week",
    city: "New York",
    state: "New York, USA",
    month: 2,
    url: "https://www.noirfw.com",
    urlKind: "official site",
    latest: "13 Feb 2026 (Season 9, The Blanc, New York)",
    next: "",
  },
  {
    name: "African Fashion Week Ottawa (AFWO)",
    kind: "fashion week",
    city: "Ottawa",
    state: "Ontario, Canada",
    month: 2,
    url: "https://www.facebook.com/profile.php?id=218643385447421",
    urlKind: "official social profile",
    latest: "27 to 28 Feb 2026 (Mosaic Convention Centre)",
    next: "Sat 6 Feb 2027 (African Fashion Week Ottawa 2027, Expo, Runway and Gala Awards)",
  },
];

// Display order of the featured strip; names absent from the list are skipped.
export const FEATURED_NAMES: readonly string[] = [
  "Lagos Fashion Week",
  "Nigeria Fashion Week (with Nigeria Fashion Awards)",
  "GTCO Fashion Weekend (GTCO Fashion Collective)",
  "Africa Fashion Week Nigeria (AFWN)",
  "Epic Fashion Week (formerly Epic Show)",
  "Uyo Fashion Week",
  "Africa Fashion Week London (AFWL)",
];

// Months the collapsed calendar shows, January first; Show All Events opens the rest.
export const PREVIEW_MONTH_COUNT = 6;

const NIGERIAN_STATES: ReadonlySet<string> = new Set([
  "Lagos",
  "FCT",
  "Kaduna",
  "Cross River",
  "Edo",
  "Akwa Ibom",
  "Enugu",
  "Oyo",
  "Ogun",
  "Delta (2025) / FCT (next)",
]);

export interface MonthGroup {
  month: EventMonth;
  name: (typeof MONTH_NAMES)[number];
  events: FashionEvent[];
}

export function featuredEvents(
  events: readonly FashionEvent[] = FASHION_EVENTS,
): FashionEvent[] {
  return FEATURED_NAMES.flatMap((name) => {
    const found = events.find((event) => event.name === name);
    return found ? [found] : [];
  });
}

/** Heading text: the name without its trailing bracketed note. */
export function eventTitle(event: FashionEvent): string {
  return event.name.replace(/\s*\([^)]*\)\s*$/, "");
}

export function eventLocation(event: FashionEvent): string {
  if (NIGERIAN_STATES.has(event.state)) return event.city;
  const country = event.state.split(", ").pop() ?? event.state;
  return `${event.city}, ${country}`;
}

export function organiserLinkLabel(event: FashionEvent): string {
  return event.urlKind === "official social profile"
    ? "Organiser Profile"
    : "Organiser Site";
}

/** Date lines in display order; a date appears only when the data holds it. */
export function eventDateLines(event: FashionEvent): string[] {
  const lines = [
    event.latest
      ? `Latest edition ${event.latest}`
      : `Typically ${MONTH_NAMES[event.month - 1]}`,
  ];
  if (event.next) lines.push(`Next edition ${event.next}`);
  return lines;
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
