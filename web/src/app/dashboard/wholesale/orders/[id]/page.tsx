// One wholesale order (R122).
import type { Metadata } from "next";
import { WholesaleOrderScreen } from "@/components/trade/WholesaleOrderScreen";
import { CapabilityGate } from "@/components/ui/CapabilityState";

export const metadata: Metadata = { title: "Order — Apparule" };

export default async function WholesaleOrderPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  return (
    <CapabilityGate capability="press_buyers">
      <WholesaleOrderScreen id={decodeURIComponent(id)} />
    </CapabilityGate>
  );
}
