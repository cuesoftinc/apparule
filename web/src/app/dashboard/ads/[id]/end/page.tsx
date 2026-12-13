// AD14 · /dashboard/ads/{id}/end: end a campaign.
import type { Metadata } from "next";
import { EndCampaignScreen } from "@/components/ads/EndCampaignScreen";

export const metadata: Metadata = { title: "End Campaign — Apparule" };

export default async function EndCampaignPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  return <EndCampaignScreen id={decodeURIComponent(id)} />;
}
