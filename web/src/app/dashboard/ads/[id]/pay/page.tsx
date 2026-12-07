// AD12 · /dashboard/ads/{id}/pay: the payment.
import type { Metadata } from "next";
import { CampaignPaymentScreen } from "@/components/ads/CampaignPaymentScreen";

export const metadata: Metadata = { title: "Campaign Payment — Apparule" };

export default async function CampaignPaymentPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  return <CampaignPaymentScreen id={decodeURIComponent(id)} />;
}
