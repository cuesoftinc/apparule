// LV11 and LV6 · /dashboard/events (pages.md D-7 `/app/events`).
import type { Metadata } from "next";
import { EventsScreen } from "@/components/live/EventsScreen";

export const metadata: Metadata = { title: "Events — Apparule" };

export default async function EventsPage({
  searchParams,
}: {
  searchParams: Promise<{ week?: string }>;
}) {
  const { week } = await searchParams;
  return <EventsScreen weekSlug={week} />;
}
