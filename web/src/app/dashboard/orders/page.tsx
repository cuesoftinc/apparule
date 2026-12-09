// B3 — Requests & orders (web-implementation.md §4 route map): the list sits
// in the layout; from 880 px the index shows the first order beside it.
import type { Metadata } from "next";
import { OrdersIndex } from "@/components/dashboard/orders/OrdersIndex";

export const metadata: Metadata = {
  title: "Orders — Apparule",
};

export default function OrdersPage() {
  return <OrdersIndex />;
}
