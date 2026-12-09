// The four sample runway shows of Fashion Weeks and Runways: each is a real-looking
// event (generated pictures of its venue, front row, photographers' pit and backstage)
// and the look that walks it, scrubbed by the scroll. To add a show, run
// `make runway-scrub RUNWAY_SRC=<clip> RUNWAY_OUT=public/landing/events/<id>-walk`,
// add its four pictures as `<id>-<venue|front|pit|backstage>.avif` and one entry here.
import type { RunwayClip } from "./runway-clips";

export type EventPictureKind = "venue" | "front" | "pit" | "backstage";

export const EVENT_PICTURES: readonly {
  kind: EventPictureKind;
  label: string;
}[] = [
  { kind: "venue", label: "The Runway" },
  { kind: "front", label: "Front Row" },
  { kind: "pit", label: "Photographers’ Pit" },
  { kind: "backstage", label: "Backstage" },
];

export interface RunwayEvent {
  id: string;
  name: string;
  date: string;
  city: string;
  designer: string;
  look: string;
  /** What the venue looks like, for the pictures' descriptions. */
  venue: string;
  clip: RunwayClip;
}

const SHAPE = { aspect: 720 / 1280, seconds: 10 } as const;

export const RUNWAY_EVENTS: readonly RunwayEvent[] = [
  {
    id: "blue",
    name: "Cobalt Couture Week",
    date: "October 2027",
    city: "Lagos",
    designer: "Atelier Zainab",
    look: "Blue Wax-Print Mermaid Gown",
    venue: "a white runway between blush-pink drapes",
    clip: {
      id: "blue-walk",
      dir: "/landing/events",
      fashionWeek: "Cobalt Couture Week",
      poster: "/landing/events/blue-walk-first.avif",
      ...SHAPE,
    },
  },
  {
    id: "emerald",
    name: "Emerald Hour Fashion Night",
    date: "November 2027",
    city: "Accra",
    designer: "House of Adé",
    look: "Emerald Lace Gown with Gold Corset",
    venue: "a polished wood runway in a dark hall with warm spotlights",
    clip: {
      id: "runway-scrub",
      dir: "/landing/runway",
      fashionWeek: "Emerald Hour Fashion Night",
      poster: "/landing/runway/runway-scrub-first.avif",
      ...SHAPE,
    },
  },
  {
    id: "agbada",
    name: "Gold Thread Menswear Show",
    date: "June 2027",
    city: "London",
    designer: "Kola Studio",
    look: "White and Gold Agbada",
    venue: "a wood runway between grey walls lit in warm gold",
    clip: {
      id: "agbada-walk",
      dir: "/landing/events",
      fashionWeek: "Gold Thread Menswear Show",
      poster: "/landing/events/agbada-walk-first.avif",
      ...SHAPE,
    },
  },
  {
    id: "edo",
    name: "Coral Crown Bridal Week",
    date: "February 2028",
    city: "Benin City",
    designer: "Atelier Ifeoma",
    look: "Edo Bride in Velvet and Coral Beads",
    venue: "a sage-green runway in a carved-wood heritage hall",
    clip: {
      id: "edo-walk",
      dir: "/landing/events",
      fashionWeek: "Coral Crown Bridal Week",
      poster: "/landing/events/edo-walk-first.avif",
      ...SHAPE,
    },
  },
];

/** The show's still for Reduce Motion: the model mid-runway. */
export function eventStill(id: string): string {
  return `/landing/events/${id}-still.avif`;
}

/** A picture of a show's venue. */
export function eventPicture(id: string, kind: EventPictureKind): string {
  return `/landing/events/${id}-${kind}.avif`;
}
