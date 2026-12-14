// /dashboard/reels (pages.md D-7 `/app/reels`): RL1 on the web.
// `?reel={id}` opens the player on that Reel (a tapped tile, a shared link).
import type { Metadata } from "next";
import { ReelsScreen } from "@/components/reels/ReelsScreen";
import { CapabilityGate } from "@/components/ui/CapabilityState";

export const metadata: Metadata = { title: "Reels — Apparule" };

export default async function ReelsPage({
  searchParams,
}: {
  searchParams: Promise<{ reel?: string | string[] }>;
}) {
  const { reel } = await searchParams;
  const id = (Array.isArray(reel) ? reel[0] : reel)?.trim() || null;
  return (
    <CapabilityGate capability="reels">
      <ReelsScreen key={id ?? ""} initialReelId={id} />
    </CapabilityGate>
  );
}
