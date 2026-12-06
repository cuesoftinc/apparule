// AD15 · /dashboard/ads/receipts: one row per payment.
import type { Metadata } from "next";
import { AdReceiptsScreen } from "@/components/ads/AdReceiptsScreen";

export const metadata: Metadata = { title: "Ad Receipts — Apparule" };

export default function AdReceiptsPage() {
  return <AdReceiptsScreen />;
}
