// LV7 · /dashboard/events/new: Event Create.
import type { Metadata } from "next";
import { EventCreateScreen } from "@/components/live/EventCreateScreen";

export const metadata: Metadata = { title: "New Event — Apparule" };

export default function NewEventPage() {
  return <EventCreateScreen />;
}
