// LV4 · /dashboard/live/go/{id}: Go Live · Broadcast.
import type { Metadata } from "next";
import { BroadcastScreen } from "@/components/live/BroadcastScreen";

export const metadata: Metadata = { title: "Your Live — Apparule" };

export default async function BroadcastPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  return <BroadcastScreen key={id} id={decodeURIComponent(id)} />;
}
