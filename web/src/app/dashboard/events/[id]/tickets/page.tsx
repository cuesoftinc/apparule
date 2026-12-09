// /dashboard/events/{id}/tickets: the host's ticket tiers and sales.
import type { Metadata } from "next";
import { TicketManageScreen } from "@/components/live/TicketManageScreen";

export const metadata: Metadata = { title: "Event Tickets — Apparule" };

export default async function EventTicketsPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  return <TicketManageScreen eventId={decodeURIComponent(id)} />;
}
