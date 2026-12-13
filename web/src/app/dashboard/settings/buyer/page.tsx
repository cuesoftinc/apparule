// Buyer account: store details and the staff check.
import type { Metadata } from "next";
import { BuyerPane } from "@/components/dashboard/settings/BuyerPane";

export const metadata: Metadata = { title: "Buyer account — Apparule" };

export default function Page() {
  return <BuyerPane />;
}
