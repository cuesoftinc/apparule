// /dashboard/events/{id}/press-kit: an event's press kit.
import type { Metadata } from "next";
import { PressKitScreen } from "@/components/trade/PressKitScreen";
import { AppPage } from "@/components/dashboard/page-scaffold";

export const metadata: Metadata = { title: "Press Kit — Apparule" };

export default async function Page({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  return (
    <AppPage>
      <PressKitScreen
        key={id}
        target={{ kind: "event", id: decodeURIComponent(id) }}
      />
    </AppPage>
  );
}
