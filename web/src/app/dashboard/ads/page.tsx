// AD5 · /dashboard/ads (pages.md D-7 `/app/ads`): the ads manager.
import type { Metadata } from "next";
import { AdsManagerScreen } from "@/components/ads/AdsManagerScreen";

export const metadata: Metadata = { title: "Your Campaigns — Apparule" };

export default function AdsPage() {
  return <AdsManagerScreen />;
}
