// LV6 · /dashboard/events/{id}: the events list with one event open.
import type { Metadata } from "next";
import { EventsScreen } from "@/components/live/EventsScreen";

export const metadata: Metadata = { title: "Event — Apparule" };

export default async function EventPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  return <EventsScreen selectedId={decodeURIComponent(id)} />;
}
