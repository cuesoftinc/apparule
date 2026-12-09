// AD7 to AD10 · /dashboard/ads/new: the Step Rail and the four steps.
import { Suspense } from "react";
import { NewCampaignShell } from "@/components/ads/NewCampaignShell";
import { CapabilityGate } from "@/components/ui/CapabilityState";

export default function NewCampaignLayout({
  children,
}: Readonly<{ children: React.ReactNode }>) {
  return (
    <Suspense fallback={null}>
      <CapabilityGate capability="ads_media">
        <NewCampaignShell>{children}</NewCampaignShell>
      </CapabilityGate>
    </Suspense>
  );
}
