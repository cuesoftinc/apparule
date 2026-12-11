// One sample request (R122).
import type { Metadata } from "next";
import { WholesaleSampleScreen } from "@/components/trade/WholesaleSampleScreen";
import { CapabilityGate } from "@/components/ui/CapabilityState";

export const metadata: Metadata = { title: "Sample Request — Apparule" };

export default async function WholesaleSamplePage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  return (
    <CapabilityGate capability="press_buyers">
      <WholesaleSampleScreen id={decodeURIComponent(id)} />
    </CapabilityGate>
  );
}
