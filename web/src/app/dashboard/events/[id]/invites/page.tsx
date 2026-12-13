// /dashboard/events/{id}/invites: the host invites designers to the event.
import type { Metadata } from "next";
import { HostInvitesScreen } from "@/components/live/HostInvitesScreen";

export const metadata: Metadata = { title: "Invite Designers — Apparule" };

export default async function EventInvitesPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  return <HostInvitesScreen eventId={decodeURIComponent(id)} />;
}
