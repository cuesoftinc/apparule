// The tags of /e/{id}: title, description, canonical and the event's own card, drawn from the event a visitor may read.
import type { Metadata } from "next";
import { cardImage, openGraph, twitter } from "@/data/seo";
import type { EventPreview } from "@/models/repositories/event-preview-repo";

const DESCRIPTION_MAX = 200;

const clip = (text: string): string => {
  const flat = text.replace(/\s+/g, " ").trim();
  return flat.length <= DESCRIPTION_MAX
    ? flat
    : `${flat.slice(0, DESCRIPTION_MAX - 1).trimEnd()}…`;
};

export const whenOf = (startsAt: string, timezone?: string): string =>
  new Date(startsAt).toLocaleDateString("en-GB", {
    day: "numeric",
    month: "long",
    year: "numeric",
    timeZone: timezone || "UTC",
  });

export function eventMetadata(
  id: string,
  event: EventPreview | null,
): Metadata {
  const path = `/e/${id}`;
  // An event nobody may read is a 404: it is not indexed.
  if (!event)
    return {
      title: "Event — Apparule",
      robots: { index: false, follow: false },
    };
  const title = `${event.title} — Apparule`;
  const description =
    clip(event.description ?? "") ||
    `${event.title}, ${whenOf(event.starts_at, event.timezone)}, on Apparule.`;
  const card = cardImage("e", id, event.title);
  return {
    title,
    description,
    alternates: { canonical: path },
    openGraph: { ...openGraph(path, title, description), images: [card] },
    twitter: { ...twitter(title, description), images: [card] },
  };
}
