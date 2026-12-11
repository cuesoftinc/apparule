"use client";

// What a shopper reads under an order's amount: the estimate in their own
// currency (labelled as one) and, at pay time, the currency the charge is made in.
import { useFxRates } from "@/controllers/use-fx-rates";
import { useViewerCurrency } from "@/controllers/use-viewer-currency";
import { approxByLocale, formatMoney } from "@/lib/format";

export function orderCurrencyLine({
  cents,
  currency,
  viewerCurrency,
  rates,
  locale,
  showCharge,
}: {
  cents: number;
  currency: string;
  viewerCurrency: string | null;
  rates: Parameters<typeof approxByLocale>[3];
  locale?: string;
  showCharge: boolean;
}): string {
  const converted = approxByLocale(
    cents,
    currency,
    viewerCurrency,
    rates,
    locale,
  );
  return [
    converted ? `About ${converted} at today’s rates` : "",
    showCharge
      ? `You’ll be charged ${formatMoney(cents, currency, { disambiguate: true })}`
      : "",
  ]
    .filter(Boolean)
    .join(" · ");
}

export function OrderCurrencyNote({
  cents,
  currency,
  showCharge = false,
}: {
  cents: number;
  currency: string;
  showCharge?: boolean;
}) {
  const line = orderCurrencyLine({
    cents,
    currency,
    viewerCurrency: useViewerCurrency(),
    rates: useFxRates(),
    locale: typeof navigator === "undefined" ? undefined : navigator.language,
    showCharge,
  });
  if (!line) return null;
  return (
    <p
      className="px-page text-micro text-text-2 md:px-0"
      data-testid="order-currency-note"
    >
      {line}
    </p>
  );
}
