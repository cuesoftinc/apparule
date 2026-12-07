// LV3 · /dashboard/live/go: Go Live · Setup.
import type { Metadata } from "next";
import { GoLiveScreen } from "@/components/live/GoLiveScreen";
import { CapabilityGate } from "@/components/ui/CapabilityState";

export const metadata: Metadata = { title: "Go Live — Apparule" };

export default function GoLivePage() {
  return (
    <CapabilityGate capability="live">
      <GoLiveScreen />
    </CapabilityGate>
  );
}
