"use client";

// AD12 · Campaign Payment: the budget, its VAT line and the total, paid once
// the review has passed, then the receipt.
import { Info } from "@/components/icons";
import { useEffect, useState } from "react";
import { useAuth } from "@/auth/AuthContext";
import { useAdCampaign, useAdPay } from "@/controllers/use-ads";
import { adsRepo } from "@/models/repositories/ads-repo";
import type { AdReceipt } from "@/models/entities/ads";
import { AdPayBox } from "./AdPayBox";
import { SummaryRows, amountRows } from "./AdSummary";
import { AdsBody, AdsPage } from "./AdsPage";
import { ButtonLink } from "@/components/ui/Button";
import { AdsStateMessage } from "./AdsStateMessage";
import { ReviewSkeleton } from "./AdsSkeleton";
import { CampaignRow, CampaignThumb } from "./CampaignRow";
import { ReceiptRow } from "./ReceiptRow";
import {
  currencyFieldLabel,
  formatDateSpan,
  formatMoneyExact,
} from "./ads-format";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { PageState } from "@/components/dashboard/page-scaffold";

const ADS_HOME = "/dashboard/ads";

export function CampaignPaymentScreen({ id }: { id: string }) {
  const t = useT();
  const { account } = useAuth();
  const { state, reload } = useAdCampaign(id);
  const { state: pay, pay: doPay } = useAdPay(id);
  const [receipt, setReceipt] = useState<AdReceipt | null>(null);

  const paid = pay.status === "paid";
  useEffect(() => {
    if (!paid) return;
    let live = true;
    adsRepo.receipts().then(
      (page) => {
        if (live)
          setReceipt(page.items.find((r) => r.campaign_id === id) ?? null);
      },
      () => undefined,
    );
    return () => {
      live = false;
    };
  }, [paid, id]);

  const page = {
    title: N_("Campaign Payment"),
    backHref: `${ADS_HOME}/${id}/review`,
    backLabel: N_("Back to the review"),
  };

  if (state.status === "loading") {
    return (
      <AdsPage testId="campaign-payment" state="loading" {...page}>
        <AdsBody>
          <ReviewSkeleton />
        </AdsBody>
      </AdsPage>
    );
  }
  if (state.status === "error") {
    return (
      <AdsPage testId="campaign-payment" state="error" {...page}>
        <PageState>
          <AdsStateMessage
            kind={state.offline ? "offline" : "error"}
            title={t("Couldn’t load this payment")}
            body={t("Check your connection and try again.")}
            actionLabel={t("Try Again")}
            onAction={reload}
          />
        </PageState>
      </AdsPage>
    );
  }
  if (state.status === "denied") {
    return (
      <AdsPage testId="campaign-payment" state="denied" {...page}>
        <PageState>
          <AdsStateMessage
            kind="denied"
            title={t("This campaign isn’t available")}
            body={t(
              "It may have been removed, or it belongs to another account.",
            )}
            actionLabel={t("Back to Campaigns")}
            actionHref={ADS_HOME}
          />
        </PageState>
      </AdsPage>
    );
  }

  const campaign = pay.status === "paid" ? pay.campaign : state.data.campaign;
  const { rows, totalMinor } = amountRows(
    campaign.budget_minor,
    campaign.currency,
    account?.profile_location?.country,
  );
  const settled = campaign.paid === true || paid;
  const waiting = !settled && campaign.status !== "approved";
  const meta = `${formatMoneyExact(campaign.budget_minor, campaign.currency)} · ${formatDateSpan(campaign.starts_at, campaign.ends_at)}`;
  // From 744 the full Campaign Row (with its status), as Review, End and
  // Add Budget draw it; the phone keeps its centred summary.
  const thumb = (
    <>
      <CampaignRow
        campaign={campaign}
        href={`${ADS_HOME}/${campaign.id}`}
        metaOverride={meta}
        className="hidden px-0 md:-ms-3 md:flex"
      />
      <div className="mt-2 flex items-center justify-center gap-3 md:hidden">
        <CampaignThumb src={campaign.creative.media_url} alt="" />
        <span className="flex flex-col">
          <span className="text-body font-semibold text-text">
            {campaign.name}
          </span>
          <span className="tnum text-caption text-text-2">{meta}</span>
        </span>
      </div>
    </>
  );

  return (
    <AdsPage
      testId="campaign-payment"
      state={paid ? "paid" : pay.status}
      {...page}
    >
      {waiting ? (
        <>
          <div className="md:mt-6">{thumb}</div>
          <PageState>
            <AdsStateMessage
              kind="empty"
              title={t("Nothing to pay yet")}
              body={t("You can pay once the review has passed.")}
              actionLabel={t("See the Review")}
              actionHref={`${ADS_HOME}/${id}/review`}
            />
          </PageState>
        </>
      ) : (
        <AdsBody
          actions={
            settled ? (
              <div className="mt-6 md:mt-8">
                <ButtonLink href={`${ADS_HOME}/${campaign.id}`}>
                  {t("View Campaign")}
                </ButtonLink>
              </div>
            ) : undefined
          }
          aside={
            <>
              <div className="mt-6 lg:mt-0">
                <AdPayBox
                  totalMinor={totalMinor}
                  currency={campaign.currency}
                  currencyLabel={currencyFieldLabel(campaign.currency)}
                  state={settled && !paid ? { status: "paid", campaign } : pay}
                  onPay={() => void doPay()}
                />
              </div>
              {settled ? null : (
                <div className="mx-auto mt-6 flex w-full max-w-[336px] items-center gap-3 border-b border-border px-1 pb-3 md:mx-0 md:max-w-none md:px-0">
                  <Info
                    size={20}
                    className="shrink-0 text-accent"
                    aria-hidden
                  />
                  <div className="flex flex-col">
                    <p className="text-body font-semibold text-text">
                      {t("Paid once, up front")}
                    </p>
                    <p className="text-caption text-text-2">
                      {t(
                        "Budget you do not spend is refunded when the ad ends.",
                      )}
                    </p>
                  </div>
                </div>
              )}
            </>
          }
        >
          {thumb}
          <SummaryRows className="mt-6" rows={rows} />
          {settled && receipt ? (
            <div className="mt-6">
              <ReceiptRow
                receipt={receipt}
                href={`${ADS_HOME}/${campaign.id}`}
              />
            </div>
          ) : null}
        </AdsBody>
      )}
    </AdsPage>
  );
}
