// B7 sub-screen — Notifications.
import type { Metadata } from "next";
import { NotificationsPane } from "@/components/dashboard/settings/NotificationsPane";

export const metadata: Metadata = {
  title: "Notification settings — Apparule",
};

export default function NotificationsPage() {
  return <NotificationsPane />;
}
