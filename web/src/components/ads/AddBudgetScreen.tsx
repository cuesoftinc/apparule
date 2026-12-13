"use client";

// AD14 · Add Budget: an extra amount for a campaign, its estimate, VAT and a
// second charge on the same campaign.
import { useEffect, useState } from "react";
import { useAuth } from "@/auth/AuthContext";
import { useAdCampaign, useAdPay } from "@/controllers/use-ads";
import { currencySymbol, inputToMinor } from "@/lib/format";
import { ApiError } from "@/lib/api";
import { adsRepo } from "@/models/repositories/ads-repo";
import type { AdEstimate, AdRateCard } from "@/models/entities/ads";
import type { EstimateState } from "@/controllers/use-ad-draft";
import { AdPayBox } from "./AdPayBox";
import { SummaryRows, amountRows } from "./AdSummary";
import { TextField } from "@/components/ui/FormFields";
import { AdsBody, AdsPage } from "./AdsPage";
import { ButtonLink } from "@/components/ui/Button";
import { AdsStateMessage } from "./AdsStateMessage";
import { ReviewSkeleton } from "./AdsSkeleton";
import { CampaignRow } from "./CampaignRow";
import { EstimateCard } from "./EstimateCard";
import { currencyFieldLabel, formatAmountPlain } from "./ads-format";
import { placementsFor } from "./placements";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { PageState } from "@/components/dashboard/page-scaffold";

const ADS_HOME = "/dashboard/ads";

export function AddBudgetScreen({ id }: { id: string }) {
  const t = useT();
  const { account } = useAuth();
  const { state, reload } = useAdCampaign(id);
  const { state: pay, pay: doPay, reset } = useAdPay(id);
  const [rate, setRate] = useState<AdRateCard | null>(null);
  const [text, setText] = useState<string | null>(null);
  const [estimate, setEstimate] = useState<EstimateState>({ status: "idle" });
  const [attempt, setAttempt] = useState(0);
  const [saveError, setSaveError] = useState(false);

  const campaign = state.status === "ready" ? state.data.campaign : null;
  const currency = campaign?.currency ?? "";

  useEffect(() => {
    if (!currency) return;
    let live = true;
    adsRepo.rateCard(currency).then(
      (card) => {
        if (live) setRate(card);
      },
      () => undefined,
    );
    return () => {
      live = false;
    };
  }, [currency]);

  // The least the campaign's own placements run on, as the estimate holds
  // it (a story's minimum is above a feed post's).
  const placed = campaign ? placementsFor(campaign.placements) : [];
  const minMinor = rate
    ? Math.max(
        rate.min_budget_minor ?? 0,
        ...rate.placements
          .filter((p) => placed.includes(p.placement))
          .map((p) => p.min_budget_minor ?? 0),
      )
    : 0;
  const fallbackText =
    minMinor && currency ? formatAmountPlain(minMinor, currency) : "";
  const value = text ?? fallbackText;
  const extra = currency ? inputToMinor(value, currency) : null;
  const tooLow = extra !== null && minMinor > 0 && extra < minMinor;
  const estimateKey = `${extra}|${currency}|${attempt}`;

  useEffect(() => {
    if (!campaign || extra === null || extra <= 0 || tooLow) return;
    let live = true;
    const timer = setTimeout(() => {
      adsRepo
        .estimate({
          placements: placementsFor(campaign.placements),
          audience: campaign.audience,
          budget_minor: extra,
          currency: campaign.currency,
          starts_at: campaign.starts_at,
          ends_at: campaign.ends_at,
        })
        .then(
          (e: AdEstimate) => {
            if (live) setEstimate({ status: "ready", estimate: e });
          },
          (error: unknown) => {
            if (!live) return;
            const min =
              error instanceof ApiError
                ? (error.details?.min_budget_minor as number | undefined)
                : undefined;
            if (error instanceof ApiError && error.code === "budget_too_low") {
              setEstimate({
                status: "too_low",
                minBudgetMinor: min ?? minMinor,
              });
            } else {
              setEstimate({ status: "error" });
            }
          },
        );
    }, 250);
    return () => {
      live = false;
      clearTimeout(timer);
    };
    // estimateKey carries the inputs the request reads.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [estimateKey, campaign?.id]);

  const page = {
    title: N_("Add Budget"),
    backHref: `${ADS_HOME}/${id}`,
    backLabel: N_("Back to the campaign"),
  };

  if (state.status === "loading") {
    return (
      <AdsPage testId="add-budget" state="loading" {...page}>
        <AdsBody>
          <ReviewSkeleton />
        </AdsBody>
      </AdsPage>
    );
  }
  if (state.status === "error") {
    return (
      <AdsPage testId="add-budget" state="error" {...page}>
        <PageState>
          <AdsStateMessage
            kind={state.offline ? "offline" : "error"}
            title={t("Couldn’t load this campaign")}
            body={t("Check your connection and try again.")}
            actionLabel={t("Try Again")}
            onAction={reload}
          />
        </PageState>
      </AdsPage>
    );
  }
  if (state.status === "denied" || !campaign) {
    return (
      <AdsPage testId="add-budget" state="denied" {...page}>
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

  const valid = extra !== null && !tooLow && extra > 0;
  const { rows, totalMinor } = amountRows(
    extra ?? 0,
    campaign.currency,
    account?.profile_location?.country,
  );
  const paid = pay.status === "paid";

  const submit = async () => {
    if (extra === null || !valid) return;
    setSaveError(false);
    try {
      await adsRepo.update(campaign.id, {
        budget_minor: campaign.budget_minor + extra,
      });
    } catch {
      setSaveError(true);
      return;
    }
    await doPay();
  };

  return (
    <AdsPage testId="add-budget" state={paid ? "paid" : pay.status} {...page}>
      {paid ? (
        <AdsBody
          aside={
            <div className="mt-6 lg:mt-0">
              <AdPayBox
                totalMinor={totalMinor}
                currency={campaign.currency}
                currencyLabel={currencyFieldLabel(campaign.currency)}
                state={pay}
                onPay={() => undefined}
              />
            </div>
          }
          actions={
            <div className="mt-8">
              <ButtonLink href={`${ADS_HOME}/${campaign.id}`}>
                {t("View Campaign")}
              </ButtonLink>
            </div>
          }
        >
          <CampaignRow
            campaign={campaign}
            href={`${ADS_HOME}/${campaign.id}`}
            className="px-0 md:-ms-3"
          />
        </AdsBody>
      ) : (
        <AdsBody
          aside={
            <>
              <SummaryRows className="mt-4 lg:mt-0" rows={rows} />
              {saveError ? (
                <p
                  role="alert"
                  className="mt-4 text-center text-caption font-semibold text-error"
                >
                  {t("Couldn’t add the budget")}
                </p>
              ) : null}
              <div className="mt-6">
                <AdPayBox
                  totalMinor={totalMinor}
                  currency={campaign.currency}
                  currencyLabel={currencyFieldLabel(campaign.currency)}
                  state={pay}
                  onPay={() => void submit()}
                  disabled={!valid}
                />
              </div>
            </>
          }
        >
          <CampaignRow
            campaign={campaign}
            href={`${ADS_HOME}/${campaign.id}`}
            className="px-0 md:-ms-3"
          />
          <TextField
            className="mt-6"
            label={t("Extra Budget")}
            prefix={currencySymbol(campaign.currency)}
            inputMode="decimal"
            autoComplete="off"
            value={value}
            onChange={(e) => {
              setText(e.target.value.replace(/[^\d.,]/g, ""));
              reset();
            }}
            error={
              tooLow
                ? t("Enter at least {amountPlain}", {
                    amountPlain: formatAmountPlain(minMinor, campaign.currency),
                  })
                : null
            }
          />
          <div className="mt-6">
            <EstimateCard
              state={
                tooLow
                  ? { status: "too_low", minBudgetMinor: minMinor }
                  : valid
                    ? estimate
                    : { status: "idle" }
              }
              currency={campaign.currency}
              budgetMinor={extra}
              extending
              cpmMinor={
                rate?.placements.find((p) => p.placement === "feed")?.cpm_minor
              }
              onRetry={() => {
                setEstimate({ status: "loading" });
                setAttempt((n) => n + 1);
              }}
            />
          </div>
        </AdsBody>
      )}
    </AdsPage>
  );
}
