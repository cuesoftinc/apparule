// Staff disputes: settle an order under dispute (staff only).
import type { Metadata } from "next";
import { DisputesView } from "@/components/dashboard/moderation/DisputesView";

export const metadata: Metadata = {
  title: "Disputes — Apparule",
};

export default function DisputesPage() {
  return <DisputesView />;
}
