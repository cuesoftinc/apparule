"use client";

// The new-campaign console on the desktop page scaffold, with the draft
// shared by the four steps: under 744 the phone column; from 744 the title
// "New Campaign" left at the content edge and the step at reading width;
// from 1024 the Step Rail sits in a column on the left beside the step (the
// step's header spans both, see AdsStepFrame).
import { usePathname } from "next/navigation";
import type { ReactNode } from "react";
import { AppPage } from "@/components/dashboard/page-scaffold";
import { AdDraftProvider } from "@/controllers/use-ad-draft";
import { StepRail, AD_STEPS } from "./StepRail";
import { useT } from "@/i18n/I18nProvider";

export function stepIndexFor(pathname: string): number {
  const found = AD_STEPS.findIndex((s) => pathname.endsWith(`/${s.key}`));
  return found === -1 ? 0 : found;
}

export function NewCampaignShell({ children }: { children: ReactNode }) {
  const t = useT();
  const pathname = usePathname();
  const current = stepIndexFor(pathname);
  return (
    <AdDraftProvider>
      <AppPage className="max-md:px-6 max-md:pb-10">
        <div
          data-testid="new-campaign"
          className="flex flex-1 flex-col lg:grid lg:grid-cols-[232px_minmax(0,640px)] lg:grid-rows-[auto_1fr] lg:gap-x-12"
        >
          <aside
            aria-label={t("New campaign progress")}
            className="hidden lg:sticky lg:top-8 lg:col-start-1 lg:row-start-2 lg:mt-6 lg:block lg:self-start"
          >
            <StepRail current={current} reachable={current} />
          </aside>
          {children}
        </div>
      </AppPage>
    </AdDraftProvider>
  );
}
