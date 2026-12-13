// Staff reporting of shipping label cost against the shipping shoppers paid (R48).
import type { Metadata } from "next";
import { Suspense } from "react";
import { ShippingVarianceView } from "@/components/dashboard/admin/ShippingVarianceView";

export const metadata: Metadata = {
  title: "Shipping Variance — Apparule",
};

export default function ShippingVariancePage() {
  return (
    <Suspense fallback={null}>
      <ShippingVarianceView />
    </Suspense>
  );
}
