// /dashboard/reels (pages.md D-7 `/app/reels`): RL1 on the web.
import type { Metadata } from "next";
import { ReelsScreen } from "@/components/reels/ReelsScreen";
import { CapabilityGate } from "@/components/ui/CapabilityState";

export const metadata: Metadata = { title: "Reels — Apparule" };

export default function ReelsPage() {
  return (
    <CapabilityGate capability="reels">
      <ReelsScreen />
    </CapabilityGate>
  );
}
