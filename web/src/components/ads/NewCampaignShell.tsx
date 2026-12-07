"use client";

// The new-campaign console: the Step Rail on the left (tablet and desktop)
// beside the step, with the draft shared by the four steps.
import { usePathname } from "next/navigation";
import type { ReactNode } from "react";
import { AdDraftProvider } from "@/controllers/use-ad-draft";
import { AD_STEPS, StepRail } from "./StepRail";

export function stepIndexFor(pathname: string): number {
  const found = AD_STEPS.findIndex((s) => pathname.endsWith(`/${s.key}`));
  return found === -1 ? 0 : found;
}

export function NewCampaignShell({ children }: { children: ReactNode }) {
  const pathname = usePathname();
  const current = stepIndexFor(pathname);
  return (
    <AdDraftProvider>
      <div className="flex min-h-screen" data-testid="new-campaign">
        <aside className="sticky top-0 hidden h-screen w-[268px] shrink-0 border-r border-border px-3 pt-6 md:block min-[1264px]:w-[256px]">
          <h2 className="px-3 pb-4 text-body-lg font-bold text-text">
            New Campaign
          </h2>
          <StepRail current={current} reachable={current} />
        </aside>
        <div className="min-w-0 flex-1">{children}</div>
      </div>
    </AdDraftProvider>
  );
}
