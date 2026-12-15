"use client";

// Payment Box (Figma, AD12): "Pay for Ad", the total, where the card is
// entered and one pay button. Card details are entered with the payment
// provider, never here.
import { CircleAlert, CreditCard } from "@/components/icons";
import { Button } from "@/components/ui/Button";
import type { AdPayState } from "@/controllers/use-ads";
import { formatMoneyExact } from "./ads-format";
import { useT } from "@/i18n/I18nProvider";
import { PaystackFeeNote } from "@/components/checkout/PaystackFeeNote";
import { tNow } from "@/i18n/marker";

export function payErrorMessage(
  code: string | null,
  currencyLabel: string,
): string {
  return code === "provider_unavailable"
    ? tNow("Payment isn’t available for {currencyLabel} yet", {
        currencyLabel: currencyLabel,
      })
    : tNow("Payment didn’t go through");
}

export function AdPayBox({
  totalMinor,
  currency,
  currencyLabel,
  state,
  onPay,
  disabled = false,
}: {
  totalMinor: number;
  currency: string;
  /** The currency as a person reads it, for the "not available" message. */
  currencyLabel: string;
  state: AdPayState;
  onPay: () => void;
  disabled?: boolean;
}) {
  const t = useT();
  const paying = state.status === "paying";
  const unavailable =
    state.status === "error" && state.code === "provider_unavailable";
  return (
    <section
      aria-labelledby="pay-heading"
      data-testid="pay-box"
      data-state={state.status}
      className="mx-auto flex w-full max-w-[336px] flex-col gap-3 md:mx-0 md:max-w-none md:rounded-card md:border md:border-border md:p-5"
    >
      <h3 id="pay-heading" className="text-body-lg font-bold text-text">
        {t("Pay for Ad")}
      </h3>
      <div className="flex items-baseline justify-between">
        <span className="text-caption font-semibold text-text">
          {t("Total")}
        </span>
        <span className="tnum font-display text-title-lg font-semibold text-text">
          {formatMoneyExact(totalMinor, currency)}
        </span>
      </div>
      {state.status === "paid" ? (
        <p
          role="status"
          className="flex items-center gap-2 rounded-card bg-fits-tint px-3 py-2.5 text-body text-success-text"
        >
          {t("Payment received. Your ad is set to run.")}
        </p>
      ) : (
        <>
          <div
            aria-hidden
            className="flex h-12 items-center gap-2 rounded-card border border-line-strong px-3 text-body text-text-2"
          >
            <CreditCard size={18} className="text-text" />

            {t("Card number")}
          </div>
          <p className="text-micro text-text-2">
            {t("Card details are entered with our payment provider.")}
          </p>
          <PaystackFeeNote currency={currency} />
          {state.status === "error" ? (
            <p
              role="alert"
              className="flex items-center gap-2 text-caption font-semibold text-error"
            >
              <CircleAlert size={16} aria-hidden />
              {payErrorMessage(state.code, currencyLabel)}
            </p>
          ) : null}
          <Button
            onClick={onPay}
            loading={paying}
            disabled={disabled || unavailable}
            className="w-full"
          >
            {t("Pay")} {formatMoneyExact(totalMinor, currency)}
          </Button>
        </>
      )}
    </section>
  );
}
