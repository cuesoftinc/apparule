"use client";

// Campaign Detail pane (AD13): the status, the Spend Bar, the stats, the
// Daily Chart, the details and the actions of one campaign.
import Link from "next/link";
import { useRouter } from "next/navigation";
import {
  Bell,
  CircleAlert,
  Megaphone,
  Users,
  type IconComponent,
} from "@/components/icons";
import type { ReactNode } from "react";
import { Button } from "@/components/ui/Button";
import { useAdCampaign } from "@/controllers/use-ads";
import { formatCount } from "@/lib/format";
import type { AdCampaign, AdReport } from "@/models/entities/ads";
import { AdsHeaderAction } from "./AdsHeader";
import { AdsPageHeader } from "./AdsPageHeader";
import { AdsStateMessage } from "./AdsStateMessage";
import { CampaignDetailSkeleton } from "./AdsSkeleton";
import { AdStats } from "./AdStats";
import { CampaignRow } from "./CampaignRow";
import { DailyChart } from "./DailyChart";
import { SpendBar } from "./SpendBar";
import { weekChart } from "./ad-report";
import { formatReach, placementSummary } from "./ads-format";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { tNow } from "@/i18n/marker";

const ADS_HOME = "/dashboard/ads";

function Notice({
  icon: Icon,
  tone,
  title,
  body,
}: {
  icon: IconComponent;
  tone: "warn" | "accent";
  title: string;
  body: string;
}) {
  return (
    <div className="flex items-center gap-3 border-b border-border px-3 pb-3 md:px-0">
      <Icon
        size={22}
        aria-hidden
        className={tone === "warn" ? "text-warn" : "text-accent"}
      />
      <div className="flex flex-col">
        <p className="text-body font-semibold text-text">{title}</p>
        <p className="text-caption text-text-2">{body}</p>
      </div>
    </div>
  );
}

function DetailRow({
  icon: Icon,
  label,
  value,
}: {
  icon: IconComponent;
  label: string;
  value: string;
}) {
  return (
    <li className="flex items-center gap-3 px-3 py-1.5">
      <span className="grid size-9 shrink-0 place-items-center rounded-pill bg-accent-tint text-accent">
        <Icon size={18} aria-hidden />
      </span>
      <span className="flex flex-col">
        <span className="text-body font-semibold text-text">{label}</span>
        <span className="text-caption text-text-2">{value}</span>
      </span>
    </li>
  );
}

function audienceSummary(c: AdCampaign): string {
  const where = c.audience.regions?.[0]?.city;
  switch (c.audience.kind) {
    case "everyone":
      return where
        ? tNow("Everyone near {where}", { where: where })
        : tNow("Everyone 18 and over");
    case "followers":
      return tNow("People who follow you");
    default:
      return where
        ? tNow("People who like fashion near {where}", { where: where })
        : tNow("People who like fashion");
  }
}

function statsFor(report: AdReport | null) {
  const totals = report?.totals;
  return [
    { label: N_("Reached"), value: formatReach(totals?.reach ?? 0) },
    { label: N_("Clicks"), value: formatCount(totals?.clicks ?? 0) },
    { label: N_("Saves"), value: formatCount(totals?.saves ?? 0) },
  ];
}

export function CampaignDetailPane({
  id,
  onChange,
}: {
  id: string;
  /** Called with the campaign after pause or resume, so the list follows. */
  onChange?: (campaign: AdCampaign) => void;
}) {
  const t = useT();
  const router = useRouter();
  const { state, reload, act, acting, actionError } = useAdCampaign(
    id,
    onChange,
  );

  const header = (action?: ReactNode) => (
    <AdsPageHeader
      title={t("Campaign Detail")}
      backHref={ADS_HOME}
      backLabel={t("Back to campaigns")}
      action={action}
      headingLevel={2}
      hideBackFrom="split"
      className="px-2 md:px-0"
    />
  );

  if (state.status === "loading") {
    return (
      <div
        data-testid="campaign-detail"
        data-state="loading"
        className="flex min-h-full flex-1 flex-col min-[880px]:min-h-0"
      >
        {header()}
        <CampaignDetailSkeleton />
      </div>
    );
  }
  if (state.status === "error") {
    return (
      <div
        data-testid="campaign-detail"
        data-state="error"
        className="flex min-h-full flex-1 flex-col"
      >
        {header()}
        <AdsStateMessage
          className="md:my-auto"
          kind={state.offline ? "offline" : "error"}
          title={
            state.offline
              ? t("You are offline")
              : t("Couldn’t load this campaign")
          }
          body={t("Check your connection and try again.")}
          actionLabel={t("Try Again")}
          onAction={reload}
        />
      </div>
    );
  }
  if (state.status === "denied") {
    return (
      <div
        data-testid="campaign-detail"
        data-state="denied"
        className="flex min-h-full flex-1 flex-col"
      >
        {header()}
        <AdsStateMessage
          className="md:my-auto"
          kind="denied"
          title={t("This campaign isn’t available")}
          body={t(
            "It may have been removed, or it belongs to another account.",
          )}
          actionLabel={t("Back to Campaigns")}
          actionHref={ADS_HOME}
        />
      </div>
    );
  }

  const { campaign, report } = state.data;
  const chart = weekChart(report?.rows ?? []);
  const stats = statsFor(report);
  const canEnd =
    campaign.status === "active" ||
    campaign.status === "paused" ||
    campaign.status === "scheduled" ||
    campaign.status === "budget_used";
  const unshown = chart.summary === null;

  return (
    <div
      data-testid="campaign-detail"
      data-state="ready"
      data-status={campaign.status}
      className="flex min-h-full flex-1 flex-col min-[880px]:min-h-0"
    >
      {header(
        canEnd ? (
          <AdsHeaderAction href={`${ADS_HOME}/${campaign.id}/end`}>
            {t("End")}
          </AdsHeaderAction>
        ) : undefined,
      )}
      <div className="flex flex-col gap-4 px-2 pb-4 max-md:flex-1 md:mt-4 md:px-0 min-[880px]:min-h-0 min-[880px]:flex-1 min-[880px]:overflow-y-auto">
        <CampaignRow
          className="md:-mx-3"
          campaign={campaign}
          href={`${ADS_HOME}/${campaign.id}/review`}
          metaOverride={
            campaign.status === "ended"
              ? t("Reached {reach} people", {
                  reach: formatReach(report?.totals.reach ?? 0),
                })
              : undefined
          }
        />
        {campaign.status === "paused" ? (
          <Notice
            icon={CircleAlert}
            tone="warn"
            title={t("Your ad is paused")}
            body={t("People cannot see it until you resume.")}
          />
        ) : null}
        {campaign.status === "budget_used" ? (
          <Notice
            icon={Bell}
            tone="accent"
            title={t("Your budget is used")}
            body={t("Add budget to keep your ad running.")}
          />
        ) : null}
        <div className="px-3 md:px-0">
          <SpendBar
            spentMinor={campaign.spent_minor}
            budgetMinor={campaign.budget_minor}
            currency={campaign.currency}
          />
        </div>
        <AdStats items={stats} className="md:px-0" />
        <section aria-labelledby="reach-heading" className="px-3 md:px-0">
          <h2
            id="reach-heading"
            className="text-body-lg font-semibold text-text"
          >
            {t("Reach per Day")}
          </h2>
          <p className="text-caption text-text-2">
            {unshown ? t("Data appears once the ad runs") : chart.summary}
          </p>
          <div className="mt-4">
            <DailyChart values={chart.values} dayLabels={chart.labels} />
          </div>
          {unshown ? (
            <p className="mt-3 text-center text-caption text-text-2">
              {t("No reach yet. Numbers appear once your ad starts running.")}
            </p>
          ) : null}
        </section>
        <section aria-labelledby="details-heading">
          <h2
            id="details-heading"
            className="px-3 text-body font-semibold text-text md:px-0"
          >
            {t("Details")}
          </h2>
          <ul className="mt-2 flex flex-col md:-mx-3">
            <DetailRow
              icon={Megaphone}
              label={t("Placement")}
              value={placementSummary(campaign.placements)}
            />
            {campaign.status === "ended" ? (
              <DetailRow
                icon={Users}
                label={t("Audience")}
                value={audienceSummary(campaign)}
              />
            ) : null}
          </ul>
        </section>
      </div>
      <div className="sticky bottom-0 flex shrink-0 flex-col gap-2 bg-bg px-2 pb-4 pt-2 max-md:bottom-24 md:static md:px-0 md:pb-0 md:pt-4">
        {actionError ? (
          <p role="alert" className="text-center text-caption text-error">
            {actionError}
          </p>
        ) : null}
        <DetailActions
          campaign={campaign}
          acting={acting}
          onPause={() => void act("pause")}
          onResume={() => void act("resume")}
          onCopy={() => router.push(`${ADS_HOME}/new?copy=${campaign.id}`)}
        />
      </div>
    </div>
  );
}

function DetailActions({
  campaign,
  acting,
  onPause,
  onResume,
  onCopy,
}: {
  campaign: AdCampaign;
  acting: "pause" | "resume" | "end" | null;
  onPause: () => void;
  onResume: () => void;
  onCopy: () => void;
}) {
  const t = useT();
  const addBudget = (kind: "primary" | "tonal") => (
    <Link
      href={`${ADS_HOME}/${campaign.id}/budget`}
      className={
        kind === "primary"
          ? "inline-flex h-12 cursor-pointer items-center justify-center rounded-card bg-accent text-body font-bold text-on-accent transition-[color,background-color,border-color,transform] duration-120 ease-standard hover:bg-accent-pressed active:bg-accent-pressed active:scale-[0.98] motion-reduce:active:scale-100 motion-reduce:transition-none"
          : "inline-flex h-12 cursor-pointer items-center justify-center rounded-card bg-raised text-body font-bold text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
      }
    >
      {t("Add Budget")}
    </Link>
  );
  switch (campaign.status) {
    case "active":
      return (
        <>
          {addBudget("primary")}
          <Button
            kind="secondary"
            loading={acting === "pause"}
            onClick={onPause}
          >
            {t("Pause Campaign")}
          </Button>
        </>
      );
    case "paused":
      return (
        <>
          <Button loading={acting === "resume"} onClick={onResume}>
            {t("Resume Campaign")}
          </Button>
          {addBudget("tonal")}
        </>
      );
    case "budget_used":
      return addBudget("primary");
    case "scheduled":
      return addBudget("tonal");
    case "ended":
      return (
        <Button kind="secondary" onClick={onCopy}>
          {t("Copy to New Campaign")}
        </Button>
      );
    case "approved":
      return (
        <Link
          href={`${ADS_HOME}/${campaign.id}/pay`}
          className="inline-flex h-12 cursor-pointer items-center justify-center rounded-card bg-accent text-body font-bold text-on-accent transition-[color,background-color,border-color,transform] duration-120 ease-standard hover:bg-accent-pressed active:bg-accent-pressed active:scale-[0.98] motion-reduce:active:scale-100 motion-reduce:transition-none"
        >
          {t("Pay Now")}
        </Link>
      );
    default:
      return (
        <Link
          href={`${ADS_HOME}/${campaign.id}/review`}
          className="inline-flex h-12 cursor-pointer items-center justify-center rounded-card bg-raised text-body font-bold text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
        >
          {t("See Review")}
        </Link>
      );
  }
}
