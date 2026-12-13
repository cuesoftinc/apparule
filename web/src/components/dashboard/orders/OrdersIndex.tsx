"use client";

// The index of the Orders frame: from 880 px the first order opens beside
// the list (Figma Web 06 · Orders); on a phone the list stands alone.
import { OrderDetailPane } from "./OrderDetailPane";
import { useOrdersFrame } from "./OrdersFrame";

export function OrdersIndex() {
  const { first, loading, error } = useOrdersFrame();
  if (loading || error || !first) return null;
  return <OrderDetailPane key={first.id} orderId={first.id} />;
}
