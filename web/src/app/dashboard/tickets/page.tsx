// /dashboard/tickets: My Tickets, every ticket bought with its code.
import type { Metadata } from "next";
import { MyTicketsScreen } from "@/components/live/MyTicketsScreen";

export const metadata: Metadata = { title: "My Tickets — Apparule" };

export default function MyTicketsPage() {
  return <MyTicketsScreen />;
}
