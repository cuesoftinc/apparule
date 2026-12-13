// B3 — Order details (web-implementation.md §4 route map).
import type { Metadata } from "next";
import { OrderDetailsPane } from "@/components/dashboard/orders/OrderDetailsPane";

export const metadata: Metadata = {
  title: "Order details — Apparule",
};

export default async function Page({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  return <OrderDetailsPane orderId={id} />;
}
