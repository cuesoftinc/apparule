"use client";

// Ads Manager (AD5 with AD13): the campaign list on the left, the chosen
// campaign's detail on the right. Phone width shows one at a time; a list
// that is loading, empty, failed or not available for the account shows as a
// single centred column.
import clsx from "clsx";
import Link from "next/link";
import { useState } from "react";
import { Megaphone, Plus } from "lucide-react";
import { Button } from "@/components/ui/Button";
import { useAdCampaigns } from "@/controllers/use-ads";
import { useCapability } from "@/controllers/use-capabilities";
import { formatCount } from "@/lib/format";
import { AdsHeader, AdsHeaderAction } from "./AdsHeader";
import { AdsStateMessage } from "./AdsStateMessage";
import { ManagerListSkeleton } from "./AdsSkeleton";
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

const ADS_HOME = "/dashboard/ads";
const NEW_CAMPAIGN = `${ADS_HOME}/new`;

function NewCampaignButton() {
  // Without the ad checks no campaign can be submitted: no button to start one.
  if (!useCapability("ads_media")) return null;
  return (
    <Link
      href={NEW_CAMPAIGN}
      className="inline-flex h-12 w-full cursor-pointer items-center justify-center gap-2 rounded-card bg-accent text-[15px] font-bold text-on-accent transition-colors duration-120 ease-standard hover:bg-accent-pressed active:bg-accent-pressed motion-reduce:transition-none"
    >
      <Plus size={18} aria-hidden />
      New Campaign
    </Link>
  );
}

const headerAction = (
  <AdsHeaderAction href={`${ADS_HOME}/receipts`}>Receipts</AdsHeaderAction>
);

export function AdsManagerScreen({ selectedId }: { selectedId?: string }) {
  const { state, reload, replaceCampaign } = useAdCampaigns();
  const [filter, setFilter] = useState<AdStatusFilter>("all");
  const adsOn = useCapability("ads_media");

  // A single centred column while there is no list to show.
  if (state.status !== "ready" || state.data.campaigns.length === 0) {
    return (
      <div
        data-testid="ads-manager"
        data-state={state.status === "ready" ? "empty" : state.status}
        className="mx-auto flex min-h-screen w-full max-w-[640px] flex-col px-6"
      >
        <AdsHeader
          title="Your Campaigns"
          backHref="/dashboard/profile"
          backLabel="Back to your profile"
          action={state.status === "denied" ? undefined : headerAction}
        />
        <p className="px-2 text-micro text-text-2">Last 30 Days</p>
        {state.status === "loading" ? (
          <>
            <div className="mt-8">
              <ManagerListSkeleton />
            </div>
            {adsOn ? (
              <div className="mt-8">
                <Button kind="tonal" className="w-full" disabled>
                  <Plus size={18} aria-hidden />
                  New Campaign
                </Button>
              </div>
            ) : null}
          </>
        ) : null}
        {state.status === "error" ? (
          <AdsStateMessage
            kind={state.offline ? "offline" : "error"}
            title="Couldn’t load your ads"
            body="Check your connection and try again."
            actionLabel="Try Again"
            onAction={reload}
          />
        ) : null}
        {state.status === "denied" ? (
          state.reason === "minor" ? (
            <AdsStateMessage
              kind="denied"
              title="Ads aren’t available for your account"
              body="Ads are for accounts aged 18 and over."
            />
          ) : (
            <AdsStateMessage
              kind="denied"
              icon={Megaphone}
              title="Ads are for designers and brands"
              body="Switch to a designer or brand account to promote your work."
              actionLabel="Switch Account"
              actionHref="/dashboard/settings"
            />
          )
        ) : null}
        {state.status === "ready" ? (
          <AdsStateMessage
            kind="empty"
            title="No campaigns yet"
            body={
              adsOn
                ? "Boost a post or a story to reach more people who love fashion."
                : "Boosting posts isn’t available on this site yet."
            }
            actionLabel={adsOn ? "Boost a Post" : undefined}
            actionHref={adsOn ? NEW_CAMPAIGN : undefined}
          />
        ) : null}
      </div>
    );
  }

  const { campaigns, stats } = state.data;
  const visible = campaigns.filter((c) => matchesFilter(c.status, filter));
  const detailId = selectedId ?? campaigns[0]?.id;

  return (
    <div
      data-testid="ads-manager"
      data-state="ready"
      className="flex min-h-screen w-full"
    >
      <section
        aria-label="Your campaigns"
        className={clsx(
          "flex w-full flex-col px-4 md:w-[380px] md:shrink-0",
          selectedId && "hidden md:flex",
        )}
      >
        <AdsHeader
          title="Your Campaigns"
          backHref="/dashboard/profile"
          backLabel="Back to your profile"
          action={headerAction}
        />
        <p className="px-2 text-micro text-text-2">Last 30 Days</p>
        <AdStats
          className="mt-14"
          items={[
            { label: "Reached", value: formatReach(stats.reached) },
            { label: "Clicks", value: formatCount(stats.clicks) },
            { label: "Active", value: String(stats.active) },
          ]}
        />
        <div
          role="group"
          aria-label="Filter campaigns"
          className="mt-6 flex flex-wrap gap-2 px-2"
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
        <ul className="mt-4 flex flex-1 flex-col" aria-label="Campaigns">
          {visible.length === 0 ? (
            <li className="px-3 py-6 text-center text-body text-text-2">
              No campaigns match this filter
            </li>
          ) : (
            visible.map((c) => (
              <li key={c.id}>
                <CampaignRow
                  campaign={c}
                  href={`${ADS_HOME}/${c.id}`}
                  selected={c.id === detailId}
                />
              </li>
            ))
          )}
        </ul>
        <div className="sticky bottom-0 bg-bg px-2 pb-4 pt-2 max-md:bottom-24 md:pb-6">
          <NewCampaignButton />
        </div>
      </section>
      <section
        aria-label="Campaign detail"
        className={clsx(
          "min-w-0 flex-1 md:px-4",
          !selectedId && "hidden md:block",
        )}
      >
        {detailId ? (
          <CampaignDetailPane
            key={detailId}
            id={detailId}
            onChange={replaceCampaign}
          />
        ) : null}
      </section>
    </div>
  );
}
