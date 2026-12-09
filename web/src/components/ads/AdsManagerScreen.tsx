"use client";

// Ads Manager (AD5 with AD13) on the desktop page scaffold. From 744 the
// title "Your Campaigns" sits left with Receipts on the right; from 880 the
// campaign list (the 30-day stats, the status chips, the rows and New
// Campaign at its foot) sits in a column beside the chosen campaign's
// detail, both scrolling inside the viewport-tall page. Under 880 one shows
// at a time: the list at /dashboard/ads, the detail alone at its own route.
// Loading mirrors that layout; empty, failed and not-available centre in
// the space left. Under 744 the phone layout stands.
import clsx from "clsx";
import Link from "next/link";
import { useState } from "react";
import { Megaphone, Plus } from "lucide-react";
import { Button } from "@/components/ui/Button";
import { AppPage, PageState } from "@/components/dashboard/page-scaffold";
import { useAdCampaigns } from "@/controllers/use-ads";
import { useCapability } from "@/controllers/use-capabilities";
import { formatCount } from "@/lib/format";
import { AdsHeaderAction } from "./AdsHeader";
import { AdsPageHeader } from "./AdsPageHeader";
import { AdsStateMessage } from "./AdsStateMessage";
import { CampaignDetailSkeleton, ManagerListSkeleton } from "./AdsSkeleton";
import { AdStats } from "./AdStats";
import { CampaignDetailPane } from "./CampaignDetail";
import { CampaignRow } from "./CampaignRow";
import { ChoiceChip } from "./ChoiceChip";
import {
  STATUS_FILTERS,
  formatReach,
  matchesFilter,
  type AdStatusFilter,
} from "./ads-format";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

const ADS_HOME = "/dashboard/ads";
const NEW_CAMPAIGN = `${ADS_HOME}/new`;

function NewCampaignButton() {
  const t = useT();
  // Without the ad checks no campaign can be submitted: no button to start one.
  if (!useCapability("ads_media")) return null;
  return (
    <Link
      href={NEW_CAMPAIGN}
      className="inline-flex h-12 w-full cursor-pointer items-center justify-center gap-2 rounded-card bg-accent text-[15px] font-bold text-on-accent transition-[color,background-color,border-color,transform] duration-120 ease-standard hover:bg-accent-pressed active:bg-accent-pressed active:scale-[0.98] motion-reduce:active:scale-100 motion-reduce:transition-none"
    >
      <Plus size={18} aria-hidden />

      {t("New Campaign")}
    </Link>
  );
}

function ReceiptsAction() {
  const t = useT();
  return (
    <AdsHeaderAction href={`${ADS_HOME}/receipts`}>
      {t("Receipts")}
    </AdsHeaderAction>
  );
}

/** The list column from 880: 320, 360 from 1024, 400 from 1280. */
const LIST_COLUMN =
  "min-[880px]:w-[320px] min-[880px]:shrink-0 lg:w-[360px] xl:w-[400px]";

export function AdsManagerScreen({ selectedId }: { selectedId?: string }) {
  const t = useT();
  const { state, reload, replaceCampaign } = useAdCampaigns();
  const [filter, setFilter] = useState<AdStatusFilter>("all");
  const adsOn = useCapability("ads_media");
  const ready = state.status === "ready" && state.data.campaigns.length > 0;
  const loading = state.status === "loading";

  const header = (
    <AdsPageHeader
      title={t("Your Campaigns")}
      backHref="/dashboard/profile"
      backLabel={t("Back to your profile")}
      action={state.status === "denied" ? undefined : <ReceiptsAction />}
    />
  );
  const caption = (
    <p
      className={clsx(
        "px-2 text-micro text-text-2 md:px-0",
        !ready && !loading && "md:hidden",
      )}
    >
      {t("Last 30 Days")}
    </p>
  );

  // Nothing to list: the message takes the whole body, centred.
  if (!ready && !loading) {
    return (
      <AppPage className="max-md:px-6">
        <div
          data-testid="ads-manager"
          data-state={state.status === "ready" ? "empty" : state.status}
          className="contents"
        >
          {/* one block, so the state area starts right under the title */}
          <div className="flex shrink-0 flex-col">
            {header}
            {caption}
          </div>
          <PageState>
            {state.status === "error" ? (
              <AdsStateMessage
                kind={state.offline ? "offline" : "error"}
                title={t("Couldn’t load your ads")}
                body={t("Check your connection and try again.")}
                actionLabel={t("Try Again")}
                onAction={reload}
              />
            ) : state.status === "denied" ? (
              state.reason === "minor" ? (
                <AdsStateMessage
                  kind="denied"
                  title={t("Ads aren’t available for your account")}
                  body={t("Ads are for accounts aged 18 and over.")}
                />
              ) : (
                <AdsStateMessage
                  kind="denied"
                  icon={Megaphone}
                  title={t("Ads are for designers and brands")}
                  body={t(
                    "Switch to a designer or brand account to promote your work.",
                  )}
                  actionLabel={t("Switch Account")}
                  actionHref="/dashboard/settings"
                />
              )
            ) : (
              <AdsStateMessage
                kind="empty"
                title={t("No campaigns yet")}
                body={
                  adsOn
                    ? t(
                        "Boost a post or a story to reach more people who love fashion.",
                      )
                    : t("Boosting posts isn’t available on this site yet.")
                }
                actionLabel={adsOn ? t("Boost a Post") : undefined}
                actionHref={adsOn ? NEW_CAMPAIGN : undefined}
              />
            )}
          </PageState>
        </div>
      </AppPage>
    );
  }

  const campaigns = ready ? state.data.campaigns : [];
  const stats = ready ? state.data.stats : null;
  const visible = campaigns.filter((c) => matchesFilter(c.status, filter));
  // The index opens the first campaign the filter shows, so the open
  // campaign is always a marked row of the list beside it.
  const detailId = selectedId ?? visible[0]?.id;

  return (
    <AppPage fill className="max-md:px-4">
      <div
        data-testid="ads-manager"
        data-state={ready ? "ready" : "loading"}
        className="contents"
      >
        {/* On a campaign's own route under 880 the detail is the page. */}
        <div
          className={clsx(
            "flex shrink-0 flex-col",
            selectedId && "hidden min-[880px]:flex",
          )}
        >
          {header}
        </div>
        <div
          data-testid="ads-frame"
          className={clsx(
            "relative flex min-h-0 w-full flex-1 min-[880px]:gap-8",
            // alone on its own route under 880 the detail's title is the
            // page's, at the page's top margin
            selectedId ? "min-[880px]:mt-6" : "md:mt-6",
          )}
        >
          <section
            aria-label={t("Your campaigns")}
            className={clsx(
              "flex w-full flex-col min-[880px]:min-h-0",
              LIST_COLUMN,
              selectedId && "hidden min-[880px]:flex",
            )}
          >
            <div className="flex flex-1 flex-col min-[880px]:min-h-0 min-[880px]:overflow-y-auto">
              {caption}
              {stats ? (
                <AdStats
                  className="mt-14 md:mt-3 md:px-0"
                  items={[
                    { label: N_("Reached"), value: formatReach(stats.reached) },
                    { label: N_("Clicks"), value: formatCount(stats.clicks) },
                    { label: N_("Active"), value: String(stats.active) },
                  ]}
                />
              ) : (
                <div className="mt-14 md:mt-3">
                  <ManagerListSkeleton />
                </div>
              )}
              {ready ? (
                <>
                  <div
                    role="group"
                    aria-label={t("Filter campaigns")}
                    className="mt-6 flex flex-wrap gap-2 px-2 md:px-0"
                  >
                    {STATUS_FILTERS.map((f) => (
                      <ChoiceChip
                        key={f.key}
                        label={f.label}
                        selected={filter === f.key}
                        onClick={() => setFilter(f.key)}
                      />
                    ))}
                  </div>
                  <ul
                    className="mt-4 flex flex-1 flex-col md:-mx-4"
                    aria-label={t("Campaigns")}
                  >
                    {visible.length === 0 ? (
                      // from 880 the pane beside the list says so
                      <li className="px-3 py-6 text-center text-body text-text-2 min-[880px]:hidden">
                        {t("No campaigns match this filter")}
                      </li>
                    ) : (
                      visible.map((c) => (
                        <li key={c.id}>
                          <CampaignRow
                            campaign={c}
                            href={`${ADS_HOME}/${c.id}`}
                            selected={c.id === detailId}
                            inList
                          />
                        </li>
                      ))
                    )}
                  </ul>
                </>
              ) : null}
            </div>
            {ready ? (
              <div className="sticky bottom-0 bg-bg px-2 pb-4 pt-2 max-md:bottom-24 md:px-0 md:pb-6 min-[880px]:static min-[880px]:pb-0 min-[880px]:pt-4">
                <NewCampaignButton />
              </div>
            ) : adsOn ? (
              <div className="mt-8 md:px-0 min-[880px]:mt-4">
                <Button kind="tonal" className="w-full" disabled>
                  <Plus size={18} aria-hidden />

                  {t("New Campaign")}
                </Button>
              </div>
            ) : null}
          </section>
          <section
            aria-label={t("Campaign detail")}
            className={clsx(
              "min-w-0 flex-1 flex-col max-md:-mx-4 min-[880px]:min-h-0",
              selectedId ? "flex" : "hidden min-[880px]:flex",
            )}
          >
            {!ready ? (
              <div
                data-testid="campaign-detail"
                data-state="loading"
                className="flex min-h-full flex-1 flex-col min-[880px]:min-h-0"
              >
                <AdsPageHeader
                  title={t("Campaign Detail")}
                  backHref={ADS_HOME}
                  backLabel={t("Back to campaigns")}
                  headingLevel={2}
                  hideBackFrom="split"
                  className="px-2 md:px-0"
                />
                <CampaignDetailSkeleton />
              </div>
            ) : detailId ? (
              <CampaignDetailPane
                key={detailId}
                id={detailId}
                onChange={replaceCampaign}
              />
            ) : null}
          </section>
          {ready && !detailId ? (
            // From 880 the filter's empty state is the page's: centred across
            // the whole content area, as the Ads and Orders empty states are,
            // not in the empty detail column beside a blank list.
            <div
              data-testid="campaign-detail"
              data-state="filtered-out"
              className="pointer-events-none absolute inset-0 hidden items-center justify-center min-[880px]:flex"
            >
              <AdsStateMessage
                className="pointer-events-auto"
                kind="empty"
                title={t("No campaigns match this filter")}
                body={t("Pick another status to see those campaigns.")}
              />
            </div>
          ) : null}
        </div>
      </div>
    </AppPage>
  );
}
