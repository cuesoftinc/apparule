// LV2 · /dashboard/live/{id}: the Live Viewer.
import type { Metadata } from "next";
import { LiveViewerScreen } from "@/components/live/LiveViewerScreen";
import { CapabilityGate } from "@/components/ui/CapabilityState";

export const metadata: Metadata = { title: "Live — Apparule" };

export default async function LivePage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  return (
    <CapabilityGate capability="live">
      <LiveViewerScreen key={id} id={decodeURIComponent(id)} />
    </CapabilityGate>
  );
}
