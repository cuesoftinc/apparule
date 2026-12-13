"use client";

// AD9 · Budget and Dates: the currency, the total budget, the run dates and
// the start time, with the estimate they buy.
import { useRouter } from "next/navigation";
import { useState } from "react";
import {
  budgetMinor,
  placementsOf,
  useAdDraft,
  useAdEstimate,
} from "@/controllers/use-ad-draft";
import { currencySymbol } from "@/lib/format";
import { AdsContinue } from "./AdsContinue";
import { AdsCurrencyDialog } from "./AdsCurrencyDialog";
import { AdsDateDialog, MAX_RUN_DAYS } from "./AdsDateDialog";
import { DialogField, TextField } from "@/components/ui/FormFields";
import { AdsStepFrame } from "./AdsStepFrame";
import { AdsTimeDialog } from "./AdsTimeDialog";
import { EstimateCard } from "./EstimateCard";
import { daysBetween, labelYmd, ymd } from "./calendar-days";
import { currencyFieldLabel, formatAmountPlain } from "./ads-format";
import { stepHref } from "./StepRail";
import { useT } from "@/i18n/I18nProvider";
import { tNow } from "@/i18n/marker";

export function BudgetStep() {
  const t = useT();
  const router = useRouter();
  const { draft, update, rate } = useAdDraft();
  const [dialog, setDialog] = useState<"currency" | "dates" | "time" | null>(
    null,
  );
  const [touched, setTouched] = useState(false);
  const card = rate.status === "ready" ? rate.data : null;
  const placements = placementsOf(draft);
  const minMinor = card
    ? Math.max(
        card.min_budget_minor ?? 0,
        ...card.placements
          .filter((p) => placements.includes(p.placement))
          .map((p) => p.min_budget_minor ?? 0),
      )
    : 0;
  const cpm = card?.placements.find((p) =>
    placements.includes(p.placement),
  )?.cpm_minor;

  // The field starts on the minimum, the least a campaign can run on.
  const defaultText =
    minMinor > 0 ? formatAmountPlain(minMinor, draft.currency) : "";
  const budgetText = touched
    ? draft.budgetText
    : draft.budgetText || defaultText;
  const shown = { ...draft, budgetText };
  const { state, retry } = useAdEstimate(shown, { needBudget: true });
  const budget = budgetMinor(shown);
  const today = ymd(new Date());
  const budgetError =
    budgetText === ""
      ? null
      : budget === null
        ? tNow("Enter an amount")
        : budget < minMinor
          ? tNow("Enter at least {amountPlain}", {
              amountPlain: formatAmountPlain(minMinor, draft.currency),
            })
          : null;
  const run = daysBetween(draft.startDate, draft.endDate);
  const datesError =
    draft.startDate < today
      ? tNow("Pick a start day from today")
      : run < 1
        ? tNow("The end day comes after the start day")
        : run > MAX_RUN_DAYS
          ? tNow("A campaign runs up to {mAXRUNDAYS} days", {
              mAXRUNDAYS: MAX_RUN_DAYS,
            })
          : null;
  // No currency is known yet: the person picks one before any amount.
  const priced = draft.currency !== "";
  const currencyLabel = priced
    ? currencyFieldLabel(draft.currency)
    : tNow("Choose a currency");
  const valid =
    priced &&
    budget !== null &&
    budget >= minMinor &&
    budgetError === null &&
    datesError === null;

  return (
    <AdsStepFrame>
      <div data-testid="budget-step">
        <h2 className="mt-9 text-title font-bold text-text">
          {t("Set Budget and Dates")}
        </h2>
        <DialogField
          className="mt-2"
          label={t("Currency")}
          value={currencyLabel}
          ariaLabel={t("Currency, {currencyLabel}", {
            currencyLabel: currencyLabel,
          })}
          onOpen={() => setDialog("currency")}
        />
        {priced ? (
          <TextField
            className="mt-2"
            label={t("Total Budget")}
            prefix={currencySymbol(draft.currency)}
            inputMode="decimal"
            autoComplete="off"
            placeholder={formatAmountPlain(minMinor, draft.currency)}
            value={budgetText}
            onChange={(e) => {
              setTouched(true);
              update({ budgetText: e.target.value.replace(/[^\d.,]/g, "") });
            }}
            error={budgetError}
            helper={t("Minimum {amountPlain}", {
              amountPlain: formatAmountPlain(minMinor, draft.currency),
            })}
          />
        ) : null}
        <div className="mt-2 grid grid-cols-2 gap-x-1 md:gap-x-6">
          <DialogField
            label={t("Start Date")}
            value={labelYmd(draft.startDate)}
            error={datesError}
            onOpen={() => setDialog("dates")}
          />
          <DialogField
            label={t("End Date")}
            value={labelYmd(draft.endDate)}
            onOpen={() => setDialog("dates")}
          />
        </div>
        <DialogField
          className="mt-2"
          label={t("Start Time")}
          value={draft.startTime}
          onOpen={() => setDialog("time")}
        />
        {priced ? (
          <div className="mt-6">
            <EstimateCard
              state={budget === null ? { status: "idle" } : state}
              currency={draft.currency}
              budgetMinor={budget}
              cpmMinor={cpm}
              onRetry={retry}
            />
          </div>
        ) : null}
        <AdsContinue
          disabled={!valid}
          onClick={() => {
            update({ budgetText });
            router.push(stepHref("review"));
          }}
        />
      </div>
      <AdsCurrencyDialog
        open={dialog === "currency"}
        onOpenChange={(open) => setDialog(open ? "currency" : null)}
        currencies={card?.supported_currencies.map((c) => c.currency) ?? []}
        value={draft.currency}
        onSelect={(currency) => {
          setTouched(false);
          update({ currency, budgetText: "" });
        }}
      />
      <AdsDateDialog
        open={dialog === "dates"}
        onOpenChange={(open) => setDialog(open ? "dates" : null)}
        start={draft.startDate}
        end={draft.endDate}
        today={today}
        onApply={(startDate, endDate) => update({ startDate, endDate })}
      />
      <AdsTimeDialog
        open={dialog === "time"}
        onOpenChange={(open) => setDialog(open ? "time" : null)}
        value={draft.startTime}
        onApply={(startTime) => update({ startTime })}
      />
    </AdsStepFrame>
  );
}
