"use client";

// Receipt Row (Figma): a bars glyph, the campaign, its date, number and VAT
// note, and the amount paid in its currency.
import Link from "next/link";
import { ChartNoAxesColumn, ChevronRight } from "@/components/icons";
import { formatMoney } from "@/lib/format";
import { formatVatRate } from "@/lib/ads-vat";
import type { AdReceipt } from "@/models/entities/ads";
import { formatDayMonthYear } from "./ads-format";
import { useT } from "@/i18n/I18nProvider";
import { tNow } from "@/i18n/marker";

/** What was paid: the budget and its VAT line. */
export function receiptPaid(receipt: AdReceipt): number {
  return receipt.amount_minor + (receipt.vat?.amount_minor ?? 0);
}

/**
 * "VAT 7.5% included", or at a 0% rate the API's own reason: a zero-rated
 * export, promotion credit, or tax Apple collects. Only a 0% line that gives
 * no reason says zero-rated.
 */
export function receiptVatNote(receipt: AdReceipt): string {
  const rate = receipt.vat?.rate_bps;
  if (rate === undefined) return "";
  if (rate !== 0)
    return tNow("VAT {vatRate} included", { vatRate: formatVatRate(rate) });
  const reason = receipt.vat?.reason?.trim();
  return reason ? reason : tNow("VAT 0% (zero-rated)");
}

// From 1024 the receipts read as a table: the campaign, the date, the
// receipt number, the VAT note and the amount each in their own column.
const TABLE =
  "lg:grid lg:grid-cols-[minmax(0,1fr)_128px_104px_176px_128px_18px] lg:gap-x-4";

/** The column headings over the receipts table (1024 and wider). */
export function ReceiptTableHead() {
  const t = useT();
  return (
    <div
      aria-hidden
      className={`hidden border-b border-border pb-2 text-caption font-semibold text-text-2 ${TABLE} lg:items-end`}
    >
      <span className="ps-13">{t("Campaign")}</span>
      <span>{t("Date")}</span>
      <span>{t("Receipt")}</span>
      <span>{t("VAT")}</span>
      <span className="text-end">{t("Amount")}</span>
      <span />
    </div>
  );
}

export function ReceiptRow({
  receipt,
  href,
}: {
  receipt: AdReceipt;
  href: string;
}) {
  const t = useT();
  const note = receiptVatNote(receipt);
  const date = formatDayMonthYear(receipt.issued_at);
  return (
    <Link
      href={href}
      data-testid="receipt-row"
      className={`flex cursor-pointer items-center gap-3 rounded-card px-3 py-2 transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none ${TABLE} lg:items-center lg:rounded-none lg:border-b lg:border-border lg:px-0 lg:py-3`}
    >
      <span className="flex min-w-0 flex-1 items-center gap-3">
        <span className="grid size-10 shrink-0 place-items-center rounded-pill bg-raised text-text">
          <ChartNoAxesColumn size={18} aria-hidden />
        </span>
        <span className="flex min-w-0 flex-1 flex-col">
          <span className="truncate text-body font-semibold text-text">
            {receipt.campaign_name ?? t("Ad campaign")}
          </span>
          <span className="truncate text-micro text-text-2 lg:hidden">
            {date} · {receipt.number}
            {note ? ` · ${note}` : ""}
          </span>
        </span>
      </span>
      <span className="hidden truncate text-body text-text-2 lg:block">
        {date}
      </span>
      <span className="tnum hidden truncate text-body text-text-2 lg:block">
        {receipt.number}
      </span>
      <span className="hidden truncate text-body text-text-2 lg:block">
        {note}
      </span>
      <span className="tnum text-body font-semibold text-text lg:text-end">
        {formatMoney(receiptPaid(receipt), receipt.currency)}
      </span>
      <ChevronRight size={18} className="shrink-0 text-text-2" aria-hidden />
    </Link>
  );
}
