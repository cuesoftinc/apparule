// LV8 · /dashboard/events/{id}/attendees: the host's guest list.
import type { Metadata } from "next";
import { AttendeesScreen } from "@/components/live/AttendeesScreen";

export const metadata: Metadata = { title: "Attendees — Apparule" };

export default async function AttendeesPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  return <AttendeesScreen key={id} id={decodeURIComponent(id)} />;
}
