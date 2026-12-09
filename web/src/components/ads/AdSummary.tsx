"use client";

// Summary rows (Figma): a label on the left, its value on the right, a hairline
// between rows. The Budget and the VAT line are one pair (C67).
import { formatMoneyExact } from "./ads-format";
import { adVat } from "@/lib/ads-vat";
import { N_ } from "@/i18n/marker";

export function SummaryRows({
  rows,
  className,
}: {
  rows: { label: string; value: string }[];
  className?: string;
}) {
  return (
    <dl className={className} data-testid="ad-summary">
      {rows.map((row) => (
        <div
          key={row.label}
          className="flex items-center justify-between gap-4 border-b border-border px-3 py-4 text-body md:px-0"
        >
          <dt className="text-text">{row.label}</dt>
          <dd className="tnum text-end text-text-2">{row.value}</dd>
        </div>
      ))}
    </dl>
  );
}

/** The Budget and VAT rows for a budget, and the total they make. */
export function amountRows(
  budgetMinor: number,
  currency: string,
  country: string | null | undefined,
) {
  const vat = adVat(budgetMinor, country);
  return {
    totalMinor: vat.total_minor,
    rows: [
      { label: N_("Budget"), value: formatMoneyExact(budgetMinor, currency) },
      { label: vat.label, value: formatMoneyExact(vat.vat_minor, currency) },
    ],
  };
}
