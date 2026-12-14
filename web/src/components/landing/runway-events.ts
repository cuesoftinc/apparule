// The real Nigerian fashion shows of Fashion Weeks and Runways, in calendar
// order by their usual month (ruling R44; facts and sources in the handoff's
// research/fashion-weeks-sources.md). Each show has the walk and the four
// pictures (the runway, front row, photographers' pit, backstage) generated to
// match its staging; none is a photograph of the show or of a real person. To
// add a show, build its wide walk with `make runway-scrub RUNWAY_MODE=wide
// RUNWAY_SRC=<16:9 master from Higgsfield> RUNWAY_OUT=<dir>/<art>-wide`, its portrait walk with the
// same target at RUNWAY_MODE=crop on the same master (RUNWAY_OUT=<dir>/<art>-crop),
// add its four pictures (`<art>-<venue|front|pit|backstage>.avif` at 600 by 400 and
// `-full.avif` at 1600 by 1067), `<art>-still.avif` and `<art>-wide-still.avif`, upload
// them to the media buckets with `make landing-media-upload` (see media.ts), list
// them in public/landing/events/ASSET-LICENSES.md, and add one entry here.
import { activeLocale, isEnglish } from "@/i18n/active";
import { N_ } from "@/i18n/marker";
import { EVENTS_DIR, revised } from "./media";
import type { RunwayClip } from "./runway-clips";

export type EventPictureKind = "venue" | "front" | "pit" | "backstage";

export const EVENT_PICTURES: readonly {
  kind: EventPictureKind;
  label: string;
}[] = [
  { kind: "venue", label: N_("The Runway") },
  { kind: "front", label: N_("Front Row") },
  { kind: "pit", label: N_("Photographers’ Pit") },
  { kind: "backstage", label: N_("Backstage") },
];

const MONTHS = [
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
];

/** A show's month in the page's language; English keeps the name as written. */
export function monthName(month: string): string {
  const index = MONTHS.indexOf(month);
  if (index < 0 || isEnglish()) return month;
  return new Intl.DateTimeFormat(activeLocale(), { month: "long" }).format(
    new Date(2000, index, 1),
  );
}

export interface RunwayEvent {
  id: string;
  /** The files' prefix under the media base's events folder (the walk, the still and the four pictures). */
  art: string;
  name: string;
  /** The month the show usually runs, which is also the month of its next edition. */
  month: string;
  city: string;
  /** Only where a published source names it. */
  venue?: string;
  /** The generated look that walks. */
  look: string;
  /** Designers an organiser's own page lists for the show; omitted where none is published. */
  designers?: string;
  /** The portrait walk: the centre crop of the wide walk, for phones and portrait tablets. */
  clip: RunwayClip;
  /** The 16:9 walk down the show's own runway: desktop and landscape tablets. */
  wide: RunwayClip;
}

const SHAPE = { aspect: 720 / 1280, seconds: 10 } as const;

function walk(art: string, name: string, native1080 = false): RunwayClip {
  return {
    id: `${art}-crop`,
    dir: EVENTS_DIR,
    fashionWeek: name,
    poster: revised(`${EVENTS_DIR}/${art}-crop-first.avif`),
    ...SHAPE,
    native1080,
  };
}

const WIDE_SHAPE = { aspect: 16 / 9, seconds: 10 } as const;

function wideWalk(art: string, name: string, native1080 = false): RunwayClip {
  return {
    id: `${art}-wide`,
    dir: EVENTS_DIR,
    fashionWeek: name,
    poster: revised(`${EVENTS_DIR}/${art}-wide-first.avif`),
    ...WIDE_SHAPE,
    native1080,
  };
}

export const RUNWAY_EVENTS: readonly RunwayEvent[] = [
  {
    id: "egbaliganza",
    art: "egba",
    name: "Egbaliganza",
    month: "March",
    city: "Abeokuta",
    venue: "Ake Palace grounds",
    look: "Indigo Adire Blouse and Wrapper",
    clip: walk("egba", "Egbaliganza", true),
    wide: wideWalk("egba", "Egbaliganza", true),
  },
  {
    id: "woven-threads",
    art: "woven",
    name: "Woven Threads",
    month: "April",
    city: "Lagos",
    venue: "Kofo Abayomi Street, Victoria Island",
    look: "Hand-Woven Raffia and Aso-Oke Dress",
    clip: walk("woven", "Woven Threads", true),
    wide: wideWalk("woven", "Woven Threads", true),
  },
  {
    id: "epic-fashion-week",
    art: "epic",
    name: "Epic Fashion Week",
    month: "May",
    city: "Lagos",
    venue: "The Podium, Lekki",
    look: "Patchwork Aso-Oke Jacket Dress",
    clip: walk("epic", "Epic Fashion Week", true),
    wide: wideWalk("epic", "Epic Fashion Week", true),
  },
  {
    id: "uyo-fashion-week",
    art: "uyo",
    name: "Uyo Fashion Week",
    month: "May",
    city: "Uyo",
    venue: "Tropicana Event Centre",
    look: "Royal Blue and Gold Beaded Fusion Gown",
    clip: walk("uyo", "Uyo Fashion Week", true),
    wide: wideWalk("uyo", "Uyo Fashion Week", true),
  },
  {
    id: "coal-city-fashion-experience",
    art: "coal",
    name: "Coal City Fashion Experience",
    month: "June",
    city: "Enugu",
    look: "Black and Gold Isiagu-Print Dress",
    clip: walk("coal", "Coal City Fashion Experience", true),
    wide: wideWalk("coal", "Coal City Fashion Experience", true),
  },
  {
    id: "lagos-bridal-show",
    art: "edo",
    name: "The Lagos Bridal Show",
    month: "September",
    city: "Lagos",
    venue: "Federal Palace Hotel",
    look: "Edo Bride in Velvet and Coral Beads",
    clip: walk("edo", "The Lagos Bridal Show", true),
    wide: wideWalk("edo", "The Lagos Bridal Show", true),
  },
  {
    id: "fashion-fables-runway-africa",
    art: "emerald",
    name: "Fashion Fables Runway Africa",
    month: "October",
    city: "Abuja",
    venue: "The Blanc Grand Event Hall",
    look: "Emerald Lace Gown with Gold Corset",
    clip: walk("emerald", "Fashion Fables Runway Africa", true),
    wide: wideWalk("emerald", "Fashion Fables Runway Africa", true),
  },
  {
    id: "lagos-fashion-week",
    art: "blue",
    name: "Lagos Fashion Week",
    month: "October",
    city: "Lagos",
    venue: "Federal Palace Hotel",
    look: "Blue Wax-Print Mermaid Gown",
    clip: walk("blue", "Lagos Fashion Week", true),
    wide: wideWalk("blue", "Lagos Fashion Week", true),
  },
  {
    id: "nigeria-fashion-week",
    art: "nfw",
    name: "Nigeria Fashion Week",
    month: "October",
    city: "Abuja",
    look: "Saffron Cape Gown with Adire Print",
    clip: walk("nfw", "Nigeria Fashion Week", true),
    wide: wideWalk("nfw", "Nigeria Fashion Week", true),
  },
  {
    id: "gtco-fashion-weekend",
    art: "agbada",
    name: "GTCO Fashion Weekend",
    month: "November",
    city: "Lagos",
    venue: "GTCentre, Oniru",
    look: "White and Gold Agbada",
    designers:
      "Tongoro, FIA, Ibrahim Fernandez, Washington Roberts, Sara Chraibi, Imane Ayissi, Sukeina, House of Marvee, Ohlanna Bu Zikora, Selam Fessahaye, Kim Shui, LaQuan Smith",
    clip: walk("agbada", "GTCO Fashion Weekend", true),
    wide: wideWalk("agbada", "GTCO Fashion Weekend", true),
  },
  {
    id: "runway-coterie",
    art: "coterie",
    name: "Runway Coterie",
    month: "November",
    city: "Lagos",
    venue: "Livespot Entertarium",
    look: "Gold Corset Gown with Champagne Tulle Train",
    clip: walk("coterie", "Runway Coterie", true),
    wide: wideWalk("coterie", "Runway Coterie", true),
  },
];

/** The show's still for Reduce Motion: the model mid-runway. */
export function eventStill(art: string): string {
  return revised(`${EVENTS_DIR}/${art}-still.avif`);
}

/** A generated picture of a show's venue, 600 by 400, for the strip's thumbnails. */
export function eventPicture(art: string, kind: EventPictureKind): string {
  return revised(`${EVENTS_DIR}/${art}-${kind}.avif`);
}

/** The same picture at 1600 by 1067, for the full-screen viewer. */
export function eventPictureFull(art: string, kind: EventPictureKind): string {
  return revised(`${EVENTS_DIR}/${art}-${kind}-full.avif`);
}

/** The show's wide still for Reduce Motion: the model mid-runway, 16:9. */
export function eventWideStill(art: string): string {
  return revised(`${EVENTS_DIR}/${art}-wide-still.avif`);
}
