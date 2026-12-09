// AD11 · /dashboard/ads/{id}/review: the result of the check.
import type { Metadata } from "next";
import { CampaignReviewScreen } from "@/components/ads/CampaignReviewScreen";

export const metadata: Metadata = { title: "Campaign Review — Apparule" };

export default async function CampaignReviewPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  return <CampaignReviewScreen id={decodeURIComponent(id)} />;
}
