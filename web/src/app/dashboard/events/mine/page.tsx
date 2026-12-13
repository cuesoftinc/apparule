// /dashboard/events/mine: My Events, the host's drafts, published and past events.
import type { Metadata } from "next";
import { MyEventsScreen } from "@/components/live/MyEventsScreen";

export const metadata: Metadata = { title: "My Events — Apparule" };

export default function MyEventsPage() {
  return <MyEventsScreen />;
}
