// Staff money outcomes: payments, payouts and refunds that need a person (staff only).
import type { Metadata } from "next";
import { MoneyOutcomesView } from "@/components/dashboard/admin/MoneyOutcomesView";

export const metadata: Metadata = {
  title: "Money Outcomes — Apparule",
};

export default function MoneyOutcomesPage() {
  return <MoneyOutcomesView />;
}
