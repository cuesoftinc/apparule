// AD13 · /dashboard/ads/{id}: the manager with one campaign's detail.
import type { Metadata } from "next";
import { AdsManagerScreen } from "@/components/ads/AdsManagerScreen";

export const metadata: Metadata = { title: "Campaign Detail — Apparule" };

export default async function CampaignPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  return <AdsManagerScreen selectedId={decodeURIComponent(id)} />;
}
