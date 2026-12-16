// Return from the hosted checkout (orders, cancelled). Never indexed.
import type { Metadata } from "next";
import { CheckoutReturnView } from "@/components/checkout/CheckoutReturnView";

export const metadata: Metadata = {
  robots: { index: false, follow: false },
};

export default function Page() {
  return <CheckoutReturnView kind="orders" outcome="cancelled" />;
}
