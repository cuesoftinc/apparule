// /dashboard/events/{id}/edit: the host edits one of their events.
import type { Metadata } from "next";
import { EventCreateScreen } from "@/components/live/EventCreateScreen";

export const metadata: Metadata = { title: "Edit Event — Apparule" };

export default async function EditEventPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  return <EventCreateScreen editId={decodeURIComponent(id)} />;
}
