// LV5 · /dashboard/live/go/{id}/summary: Go Live · Summary.
import type { Metadata } from "next";
import { LiveSummaryScreen } from "@/components/live/LiveSummaryScreen";

export const metadata: Metadata = { title: "Live Ended — Apparule" };

export default async function SummaryPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  return <LiveSummaryScreen key={id} id={decodeURIComponent(id)} />;
}
