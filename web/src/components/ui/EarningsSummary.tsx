"use client";

// EarningsSummary + TransactionRow — design.md §8.2b: balance (released) /
// pending (held escrow) cards · TransactionRow kind payout / escrow-held /
// fee-line (10%) · amount tabular + provider ref.
import clsx from "clsx";
import { CreditCard, Info, ShieldCheck } from "@/components/icons";
import type { Earnings, EarningsEntry } from "@/models";
import { formatAgo, formatMoney, type MoneyOptions } from "@/lib/format";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

export interface EarningsSummaryProps extends MoneyOptions {
  earnings: Earnings;
  className?: string;
}

export function EarningsSummary({
  earnings,
  className,
  disambiguate,
}: EarningsSummaryProps) {
  const t = useT();
  return (
    <div className={clsx("grid grid-cols-2 gap-4", className)}>
      <div
        data-testid="balance-card"
        className="flex flex-col gap-1 rounded-card border border-border bg-bg-elev p-4"
      >
        {/* Figma master (97:1249): "Available" / "In escrow", green value */}
        <span className="text-caption text-text-2">{t("Available")}</span>
        <span className="tnum text-title-lg font-bold text-success">
          {formatMoney(earnings.balance_cents, earnings.currency, {
            disambiguate,
          })}
        </span>
      </div>
      <div
        data-testid="pending-card"
        className="flex flex-col gap-1 rounded-card border border-border bg-bg-elev p-4"
      >
        <span className="text-caption text-text-2">{t("In escrow")}</span>
        <span className="tnum text-title-lg font-bold text-warn">
          {formatMoney(earnings.pending_cents, earnings.currency, {
            disambiguate,
          })}
        </span>
      </div>
    </div>
  );
}

// Figma masters (97:1281): card glyph for payouts, shield for escrow,
// info for the fee line.
const KIND_META = {
  payout: { icon: CreditCard, label: N_("Payout") },
  escrow_held: { icon: ShieldCheck, label: N_("Escrow held") },
  fee_line: { icon: Info, label: N_("Platform fee (10%)") },
  escrow_frozen: { icon: ShieldCheck, label: N_("Frozen during a dispute") },
  refund: { icon: Info, label: N_("Refund to the shopper") },
} as const;

export interface TransactionRowProps extends MoneyOptions {
  entry: EarningsEntry;
  /**
   * Optional label override — the enriched-landing instances (186:140/150)
   * carry free-text first lines ("Payout to GTBank ••• 4521"); defaults to
   * the derived `{kind} · {order_number}` line.
   */
  label?: string;
  className?: string;
}

export function TransactionRow({
  entry,
  label,
  className,
  disambiguate,
}: TransactionRowProps) {
  const meta = KIND_META[entry.kind];
  const Icon = meta.icon;
  const negative = entry.amount_cents < 0;
  return (
    <div
      data-kind={entry.kind}
      className={clsx(
        "flex items-center gap-3 border-b border-border py-3",
        className,
      )}
    >
      <span className="grid size-9 shrink-0 place-items-center rounded-pill border border-border text-text-2">
        <Icon size={16} />
      </span>
      <div className="min-w-0 flex-1">
        <p className="text-body font-semibold text-text">
          {label ?? `${meta.label} · ${entry.order_number}`}
        </p>
        <p className="truncate text-micro text-text-2">
          {/* suppressHydrationWarning: the relative window ("6h", "3d")
              reads the render-time clock (PostCard convention); the ≥30d
              absolute fallback is UTC-derived, so the server and every
              client agree on the payout's calendar day. */}
          {entry.state === "sent" ? (
            <span data-testid="payout-sent">
              {N_("Sent, arrives next working day")}
            </span>
          ) : entry.state === "failed" ? (
            <span data-testid="payout-failed">{N_("Payout failed")}</span>
          ) : entry.state === "pending" ? (
            <span data-testid="payout-processing">{N_("Processing")}</span>
          ) : (
            <time dateTime={entry.created_at} suppressHydrationWarning>
              {formatAgo(entry.created_at)}
            </time>
          )}
          {entry.provider_ref ? ` · ${entry.provider_ref}` : ""}
        </p>
      </div>
      {/* Figma master: debits read in the text tokens, credits in success */}
      <span
        className={clsx(
          "tnum shrink-0 text-body font-semibold",
          negative ? "text-text" : "text-success",
        )}
      >
        {negative ? "" : "+"}
        {formatMoney(entry.amount_cents, entry.currency, { disambiguate })}
      </span>
    </div>
  );
}
