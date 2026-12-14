"use client";

// AD15 · Ad Receipts: one row per payment, in the currency it was paid in,
// filtered by currency.
import { useState } from "react";
import { CreditCard, Megaphone, Receipt } from "@/components/icons";
import { useAdReceipts } from "@/controllers/use-ads";
import { currencySymbol } from "@/lib/format";
import { PageToolbar } from "@/components/dashboard/page-scaffold";
import { AdsBody, AdsPage } from "./AdsPage";
import { AdsStateMessage } from "./AdsStateMessage";
import { ReceiptChipsSkeleton, ReceiptsSkeleton } from "./AdsSkeleton";
import { Chip } from "@/components/ui/Chip";
import { ReceiptRow, ReceiptTableHead } from "./ReceiptRow";
import { CURRENCY_NAMES } from "./ads-format";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { PageState } from "@/components/dashboard/page-scaffold";

const ADS_HOME = "/dashboard/ads";
const ALL = "all";

export function AdReceiptsScreen() {
  const t = useT();
  const { state, reload } = useAdReceipts();
  const [currency, setCurrency] = useState<string>(ALL);
  const page = {
    title: N_("Ad Receipts"),
    backHref: ADS_HOME,
    backLabel: N_("Back to campaigns"),
  };

  if (state.status === "loading") {
    return (
      <AdsPage testId="ad-receipts" state="loading" {...page}>
        <PageToolbar className="md:mt-4">
          <ReceiptChipsSkeleton />
        </PageToolbar>
        <AdsBody wide>
          <ReceiptsSkeleton />
        </AdsBody>
      </AdsPage>
    );
  }
  if (state.status === "error") {
    return (
      <AdsPage testId="ad-receipts" state="error" {...page}>
        <PageState>
          <AdsStateMessage
            kind={state.offline ? "offline" : "error"}
            title={t("Couldn’t load receipts")}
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
      <AdsPage testId="ad-receipts" state="denied" {...page}>
        <PageState>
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
        </PageState>
      </AdsPage>
    );
  }

  const receipts = state.data;
  if (receipts.length === 0) {
    return (
      <AdsPage testId="ad-receipts" state="empty" {...page}>
        <PageState>
          <AdsStateMessage
            kind="empty"
            icon={CreditCard}
            title={t("No receipts yet")}
            body={t("A receipt shows up here for every ad you pay for.")}
          />
        </PageState>
      </AdsPage>
    );
  }

  const currencies = Object.keys(CURRENCY_NAMES);
  const visible = receipts.filter(
    (r) => currency === ALL || r.currency === currency,
  );

  return (
    <AdsPage testId="ad-receipts" state="ready" {...page}>
      <PageToolbar className="md:mt-4">
        <div
          role="group"
          aria-label={t("Filter by currency")}
          className="mt-2 flex flex-wrap gap-2 px-3 md:mt-0 md:px-0"
        >
          <Chip
            label={t("All")}
            kind={currency === ALL ? "selected" : "default"}
            onClick={() => setCurrency(ALL)}
          />
          {currencies.map((code) => (
            <Chip
              key={code}
              label={currencySymbol(code)}
              aria-label={t("Receipts in {symbol}", {
                symbol: currencySymbol(code),
              })}
              kind={currency === code ? "selected" : "default"}
              onClick={() => setCurrency(code)}
            />
          ))}
        </div>
      </PageToolbar>
      <AdsBody wide>
        {visible.length > 0 ? <ReceiptTableHead /> : null}
        <ul
          aria-label={t("Receipts")}
          className="mt-4 flex flex-col gap-1 md:-mx-3 md:mt-0 lg:mx-0 lg:gap-0"
        >
          {visible.map((r) => (
            <li key={r.id}>
              <ReceiptRow receipt={r} href={`${ADS_HOME}/${r.campaign_id}`} />
            </li>
          ))}
        </ul>
        {visible.length === 0 ? (
          <p className="mt-6 flex items-center justify-center gap-2 text-body text-text-2 md:mt-12">
            <Receipt size={18} aria-hidden />

            {t("No receipts in this currency")}
          </p>
        ) : null}
      </AdsBody>
    </AdsPage>
  );
}
