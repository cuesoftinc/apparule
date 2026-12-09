// /dashboard/events/invites: the invited designer's inbox.
import type { Metadata } from "next";
import { InviteInboxScreen } from "@/components/live/InviteInboxScreen";

export const metadata: Metadata = { title: "Event Invites — Apparule" };

export default function EventInvitesInboxPage() {
  return <InviteInboxScreen />;
}
