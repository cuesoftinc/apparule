"use client";

// Receipt Row (Figma): a bars glyph, the campaign, its date, number and VAT
// note, and the amount paid in its currency.
import Link from "next/link";
import { ChartNoAxesColumn, ChevronRight } from "lucide-react";
import { formatMoney } from "@/lib/format";
import { formatVatRate } from "@/lib/ads-vat";
import type { AdReceipt } from "@/models/entities/ads";
import { formatDayMonthYear } from "./ads-format";

/** "VAT 7.5% included" or the zero-rated reason. */
export function receiptVatNote(receipt: AdReceipt): string {
  const rate = receipt.vat_rate_bp;
  if (rate === undefined) return "";
  return rate === 0
    ? "VAT 0% (zero-rated)"
    : `VAT ${formatVatRate(rate)} included`;
}

export function ReceiptRow({
  receipt,
  href,
}: {
  receipt: AdReceipt;
  href: string;
}) {
  const note = receiptVatNote(receipt);
  return (
    <Link
      href={href}
      data-testid="receipt-row"
      className="flex cursor-pointer items-center gap-3 rounded-card px-3 py-2 transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
    >
      <span className="grid size-10 shrink-0 place-items-center rounded-pill bg-raised text-text">
        <ChartNoAxesColumn size={18} aria-hidden />
      </span>
      <span className="flex min-w-0 flex-1 flex-col">
        <span className="truncate text-body font-semibold text-text">
          {receipt.campaign_name ?? "Ad campaign"}
        </span>
        <span className="truncate text-micro text-text-2">
          {formatDayMonthYear(receipt.issued_at)} · {receipt.number}
          {note ? ` · ${note}` : ""}
        </span>
      </span>
      <span className="tnum text-body font-semibold text-text">
        {formatMoney(receipt.amount_minor, receipt.currency)}
      </span>
      <ChevronRight size={18} className="shrink-0 text-text-2" aria-hidden />
    </Link>
  );
}
