// B3 — Order detail (web-implementation.md §4 route map).
import type { Metadata } from "next";
import { OrderDetailPane } from "@/components/dashboard/orders/OrderDetailPane";

export const metadata: Metadata = {
  title: "Order — Apparule",
};

export default async function OrderDetailPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  return <OrderDetailPane orderId={id} />;
}
