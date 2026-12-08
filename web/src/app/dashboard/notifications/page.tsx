// C10 on the web · /dashboard/notifications: the activity list the rail's
// Notifications dot points at.
import type { Metadata } from "next";
import { NotificationsScreen } from "@/components/dashboard/notifications/NotificationsScreen";

export const metadata: Metadata = { title: "Notifications — Apparule" };

export default function NotificationsPage() {
  return <NotificationsScreen />;
}
