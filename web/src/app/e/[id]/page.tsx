// /e/{id}: the shared event link. Anyone may read a published event, so the page carries its own title, description,
// canonical and card for search and link previews; the browser then opens the event in the app. An address that names
// no event a visitor may read is a real 404, not a redirect.
import type { Metadata } from "next";
import { headers } from "next/headers";
import { notFound } from "next/navigation";
import { eventPreviewRepo } from "@/models/repositories/event-preview-repo";
import { OpenEvent } from "./OpenEvent";
import { eventMetadata, whenOf } from "./event-metadata";

type Props = { params: Promise<{ id: string }> };

export async function generateMetadata({ params }: Props): Promise<Metadata> {
  const id = decodeURIComponent((await params).id);
  return eventMetadata(id, await eventPreviewRepo.get(id, await headers()));
}

export default async function SharedEventPage({ params }: Props) {
  const id = decodeURIComponent((await params).id);
  const caller = await headers();
  if (await eventPreviewRepo.missing(id, caller)) notFound();
  const event = await eventPreviewRepo.get(id, caller);
  return (
    <main id="main" tabIndex={-1} className="min-h-screen px-6 py-16">
      <h1 className="font-display text-3xl">{event?.title}</h1>
      {event ? (
        <p className="mt-2">{whenOf(event.starts_at, event.timezone)}</p>
      ) : null}
      <OpenEvent id={id} />
    </main>
  );
}
