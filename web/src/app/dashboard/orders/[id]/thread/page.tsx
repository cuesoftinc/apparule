// B3 — Order thread (web-implementation.md §4 route map).
import type { Metadata } from "next";
import { OrderThreadPane } from "@/components/dashboard/orders/OrderThreadPane";

export const metadata: Metadata = {
  title: "Order thread — Apparule",
};

export default async function Page({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  return <OrderThreadPane orderId={id} />;
}
