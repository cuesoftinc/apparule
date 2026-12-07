"use client";

// AD15 · Ad Receipts: one row per payment, in the currency it was paid in,
// filtered by currency.
import { useState } from "react";
import { CreditCard, Megaphone, Receipt } from "lucide-react";
import { useAdReceipts } from "@/controllers/use-ads";
import { currencySymbol } from "@/lib/format";
import { AdsHeader } from "./AdsHeader";
import { AdsPage } from "./AdsPage";
import { AdsStateMessage } from "./AdsStateMessage";
import { ReceiptsSkeleton } from "./AdsSkeleton";
import { ChoiceChip } from "./ChoiceChip";
import { ReceiptRow } from "./ReceiptRow";
import { CURRENCY_NAMES } from "./ads-format";

const ADS_HOME = "/dashboard/ads";
const ALL = "all";

export function AdReceiptsScreen() {
  const { state, reload } = useAdReceipts();
  const [currency, setCurrency] = useState<string>(ALL);
  const header = (
    <AdsHeader
      title="Ad Receipts"
      backHref={ADS_HOME}
      backLabel="Back to campaigns"
    />
  );

  if (state.status === "loading") {
    return (
      <AdsPage testId="ad-receipts" state="loading">
        {header}
        <div className="mt-4">
          <ReceiptsSkeleton />
        </div>
      </AdsPage>
    );
  }
  if (state.status === "error") {
    return (
      <AdsPage testId="ad-receipts" state="error">
        {header}
        <AdsStateMessage
          kind={state.offline ? "offline" : "error"}
          title="Couldn’t load receipts"
          body="Check your connection and try again."
          actionLabel="Try Again"
          onAction={reload}
        />
      </AdsPage>
    );
  }
  if (state.status === "denied") {
    return (
      <AdsPage testId="ad-receipts" state="denied">
        {header}
        <AdsStateMessage
          kind="denied"
          icon={Megaphone}
          title="Ads are for designers and brands"
          body="Switch to a designer or brand account to promote your work."
          actionLabel="Switch Account"
          actionHref="/dashboard/settings"
        />
      </AdsPage>
    );
  }

  const receipts = state.data;
  if (receipts.length === 0) {
    return (
      <AdsPage testId="ad-receipts" state="empty">
        {header}
        <AdsStateMessage
          kind="empty"
          icon={CreditCard}
          title="No receipts yet"
          body="A receipt shows up here for every ad you pay for."
        />
      </AdsPage>
    );
  }

  const currencies = Object.keys(CURRENCY_NAMES);
  const visible = receipts.filter(
    (r) => currency === ALL || r.currency === currency,
  );

  return (
    <AdsPage testId="ad-receipts" state="ready">
      {header}
      <div
        role="group"
        aria-label="Filter by currency"
        className="mt-2 flex flex-wrap gap-2 px-3"
      >
        <ChoiceChip
          label="All"
          selected={currency === ALL}
          onClick={() => setCurrency(ALL)}
        />
        {currencies.map((code) => (
          <ChoiceChip
            key={code}
            label={currencySymbol(code)}
            aria-label={`Receipts in ${currencySymbol(code)}`}
            selected={currency === code}
            onClick={() => setCurrency(code)}
          />
        ))}
      </div>
      <ul aria-label="Receipts" className="mt-4 flex flex-col gap-1">
        {visible.map((r) => (
          <li key={r.id}>
            <ReceiptRow receipt={r} href={`${ADS_HOME}/${r.campaign_id}`} />
          </li>
        ))}
      </ul>
      {visible.length === 0 ? (
        <p className="mt-6 flex items-center justify-center gap-2 text-body text-text-2">
          <Receipt size={18} aria-hidden />
          No receipts in this currency
        </p>
      ) : null}
    </AdsPage>
  );
}
