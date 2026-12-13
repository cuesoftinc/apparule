// Notifications — the rail's bell and the phone Home header's bell open it
// (the mobile app's Notifications screen); a static route, so it never falls
// through to the [username] profile.
import type { Metadata } from "next";
import { NotificationsView } from "@/components/dashboard/notifications/NotificationsView";

export const metadata: Metadata = {
  title: "Notifications — Apparule",
};

export default function NotificationsPage() {
  return <NotificationsView />;
}
