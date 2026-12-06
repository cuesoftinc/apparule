// B8 — Payout Account.
import type { Metadata } from "next";
import { PayoutAccountPane } from "@/components/dashboard/settings/PayoutAccountPane";

export const metadata: Metadata = {
  title: "Payout account — Apparule",
};

export default function PayoutAccountPage() {
  return <PayoutAccountPane />;
}
