// Orders and Samples: wholesale orders and sample requests, both sides (R122).
import type { Metadata } from "next";
import { WholesaleDeskScreen } from "@/components/trade/WholesaleDeskScreen";
import { CapabilityGate } from "@/components/ui/CapabilityState";

export const metadata: Metadata = { title: "Orders and Samples — Apparule" };

export default function WholesalePage() {
  return (
    <CapabilityGate capability="press_buyers">
      <WholesaleDeskScreen />
    </CapabilityGate>
  );
}
