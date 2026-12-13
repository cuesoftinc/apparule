// AD14 · /dashboard/ads/{id}/budget: add budget to a campaign.
import type { Metadata } from "next";
import { AddBudgetScreen } from "@/components/ads/AddBudgetScreen";

export const metadata: Metadata = { title: "Add Budget — Apparule" };

export default async function AddBudgetPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  return <AddBudgetScreen id={decodeURIComponent(id)} />;
}
