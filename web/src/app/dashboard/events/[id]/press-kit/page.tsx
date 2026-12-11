// /dashboard/events/{id}/press-kit: an event's press kit.
import type { Metadata } from "next";
import { PressKitScreen } from "@/components/trade/PressKitScreen";

export const metadata: Metadata = { title: "Press Kit — Apparule" };

export default async function Page({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  return (
    <PressKitScreen
      key={id}
      target={{ kind: "event", id: decodeURIComponent(id) }}
    />
  );
}
