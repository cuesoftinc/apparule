"use client";

// Estimate Card (Figma): the reach, the impressions and the total a budget
// buys, with the rate it is worked out at.
import { Pressable } from "@/components/ui/Pressable";
import type { EstimateState } from "@/controllers/use-ad-draft";
import { formatMoney } from "@/lib/format";
import { Bone } from "@/components/ui/Skeleton";
import {
  formatAmountPlain,
  formatImpressions,
  formatReach,
} from "./ads-format";
import { useT } from "@/i18n/I18nProvider";

function midpoint(low: number, high: number): number {
  return Math.round((low + high) / 2);
}

export function EstimateCard({
  state,
  currency,
  budgetMinor,
  cpmMinor,
  totalMinor,
  extending = false,
  onRetry,
}: {
  state: EstimateState;
  currency: string;
  /** The budget the estimate is for, minor units. */
  budgetMinor: number | null;
  /** Price per 1,000 for the placement, minor units. */
  cpmMinor?: number;
  /** What the third figure shows; the budget when absent. */
  totalMinor?: number;
  /** The budget extends a running ad: the low-budget note says so. */
  extending?: boolean;
  onRetry?: () => void;
}) {
  const t = useT();
  const loading = state.status === "idle" || state.status === "loading";
  const total = totalMinor ?? budgetMinor ?? 0;

  let reach = "0";
  let impressions = "0";
  let note: string | null = null;
  let noteTone: "muted" | "error" = "muted";

  if (state.status === "ready") {
    const e = state.estimate;
    impressions = formatImpressions(
      midpoint(e.impressions.low, e.impressions.high),
    );
    reach =
      "under" in e.reach
        ? "Under 1,000"
        : formatReach(midpoint(e.reach.low, e.reach.high));
    const cpm = cpmMinor ?? e.cpm_minor.feed ?? e.cpm_minor.story;
    note = cpm
      ? `${impressions} impressions at ${formatMoney(cpm, currency)} per 1,000.`
      : null;
  } else if (state.status === "too_low") {
    note = `Add at least ${formatMoney(state.minBudgetMinor, currency)} to ${extending ? "extend" : "run"} your ad.`;
    noteTone = "error";
  } else if (state.status === "error") {
    note = "Couldn’t work out the estimate.";
    noteTone = "error";
  }

  return (
    <section aria-labelledby="estimate-heading" data-testid="estimate-card">
      <h3
        id="estimate-heading"
        className="text-caption font-semibold text-text"
      >
        {t("Estimate")}
      </h3>
      {loading ? (
        <div
          role="status"
          aria-busy="true"
          aria-label={t("Estimating")}
          className="mt-3 grid grid-cols-3 gap-2 px-3 md:px-0"
        >
          {[0, 1, 2].map((i) => (
            <div key={i} className="flex flex-col gap-2">
              <Bone className="h-2.5 w-14" />
              <Bone className="h-5 w-16" />
            </div>
          ))}
        </div>
      ) : (
        <dl className="mt-3 grid grid-cols-3 gap-2 px-3 md:px-0">
          <div>
            <dt className="text-caption text-text-2">{t("Reach")}</dt>
            <dd className="tnum font-display text-title font-semibold text-text">
              {reach}
            </dd>
          </div>
          <div>
            <dt className="text-caption text-text-2">{t("Impressions")}</dt>
            <dd className="tnum font-display text-title font-semibold text-text">
              {impressions}
            </dd>
          </div>
          <div>
            <dt className="text-caption text-text-2">{t("Total")}</dt>
            <dd className="tnum font-display text-title font-semibold text-text">
              {formatMoney(total, currency)}
            </dd>
          </div>
        </dl>
      )}
      {note ? (
        <p
          role={noteTone === "error" ? "alert" : undefined}
          className={
            noteTone === "error"
              ? "mt-3 text-caption text-error"
              : "mt-3 text-caption text-text-2"
          }
        >
          {note}
          {state.status === "error" && onRetry ? (
            <>
              {" "}
              <Pressable
                type="button"
                onClick={onRetry}
                className="cursor-pointer font-semibold underline"
              >
                {t("Try Again")}
              </Pressable>
            </>
          ) : null}
        </p>
      ) : null}
      {state.status === "too_low" ? (
        <span className="sr-only">
          {t("Minimum")} {formatAmountPlain(state.minBudgetMinor, currency)}
        </span>
      ) : null}
    </section>
  );
}
