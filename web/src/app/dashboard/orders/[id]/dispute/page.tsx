// B3 — Open a dispute (web-implementation.md §4 route map).
import type { Metadata } from "next";
import { OrderDisputePane } from "@/components/dashboard/orders/OrderDisputePane";

export const metadata: Metadata = {
  title: "Open a dispute — Apparule",
};

export default async function Page({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  return <OrderDisputePane orderId={id} />;
}
