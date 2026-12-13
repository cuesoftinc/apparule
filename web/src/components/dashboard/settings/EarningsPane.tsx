"use client";

// Earnings (B9, C14): Released and Held in Escrow, the payout-account chip,
// the KYC-lapse banner and the Transactions list. Render-only over useEarnings.
import Link from "next/link";
import { useRouter } from "next/navigation";
import {
  ChartNoAxesColumn,
  ChevronRight,
  CircleAlert,
} from "@/components/icons";
import { payoutsAvailable, type EarningsEntry } from "@/models";
import { useAuth } from "@/auth/AuthContext";
import { useEarnings } from "@/controllers/use-earnings";
import { formatMoney, moneyOptionsFor } from "@/lib/format";
import { DesignerOnlyState, PaneHeader } from "./PaneParts";
import { Bone } from "@/components/ui/Skeleton";
import { SETTINGS_HOME } from "./settings-nav";
import { useT } from "@/i18n/I18nProvider";
import { N_, tNow } from "@/i18n/marker";
import { pickLocale } from "@/i18n/active";
import { ErrorState } from "@/components/ui/ErrorState";

const PAYOUT_HREF = "/dashboard/settings/payout";

const DAY = () =>
  new Intl.DateTimeFormat(pickLocale("en-GB"), {
    day: "numeric",
    month: "short",
    year: "numeric",
    timeZone: "UTC",
  });

function EntrySubline(entry: EarningsEntry): string {
  const date = DAY().format(new Date(entry.created_at));
  if (entry.kind === "payout" && entry.provider_ref) {
    return tNow("{date} · Paystack {ref}", {
      date,
      ref: entry.provider_ref.replace(/^PSTK-TRF-/, "PSK-"),
    });
  }
  const order = tNow("Order {orderNumber}", {
    orderNumber: entry.order_number.replace(/^#/, ""),
  });
  if (entry.kind === "escrow_held" && entry.release_at) {
    return tNow("Releases {date} · {order}", {
      date: DAY().format(new Date(entry.release_at)),
      order,
    });
  }
  return `${date} · ${order}`;
}

function TransactionLine({
  entry,
  disambiguate,
}: {
  entry: EarningsEntry;
  disambiguate: boolean;
}) {
  const negative = entry.amount_cents < 0;
  const label =
    entry.label ??
    (entry.kind === "fee_line"
      ? tNow("Apparule fee 10%")
      : entry.kind === "escrow_held"
        ? tNow("Held until delivery")
        : entry.kind === "escrow_frozen"
          ? tNow("Frozen during a dispute")
          : entry.kind === "refund"
            ? tNow("Refund to the shopper")
            : tNow("Payout"));
  const body = (
    <>
      <span className="grid size-10 shrink-0 place-items-center rounded-pill bg-text/5 text-text-2">
        <ChartNoAxesColumn size={20} aria-hidden />
      </span>
      <span className="flex min-w-0 flex-1 flex-col">
        <span className="text-body-lg font-medium text-text">{label}</span>
        <span className="text-caption text-text-2">{EntrySubline(entry)}</span>
      </span>
      <span className="tnum shrink-0 text-body-lg font-medium text-text">
        {formatMoney(entry.amount_cents, entry.currency, { disambiguate })}
      </span>
      {entry.request_id ? (
        <ChevronRight size={20} aria-hidden className="shrink-0 text-text-2" />
      ) : null}
    </>
  );
  const classes =
    "flex min-h-[68px] items-center gap-3 rounded-card px-3 py-2 transition-colors duration-120 ease-standard motion-reduce:transition-none";
  return (
    <li data-kind={entry.kind} data-negative={negative || undefined}>
      {entry.request_id ? (
        <Link
          href={`/dashboard/orders/${entry.request_id}`}
          className={`${classes} cursor-pointer hover:bg-text/5 active:bg-text/10`}
        >
          {body}
        </Link>
      ) : (
        <div className={classes}>{body}</div>
      )}
    </li>
  );
}

/** A text line's box at its line height, holding a bone of the given width. */
function LineBone({ line, bone }: { line: string; bone: string }) {
  return (
    <span className={`flex items-center ${line}`}>
      <Bone className={`rounded-pill ${bone}`} />
    </span>
  );
}

/**
 * Earnings loading. Under 744 the phone's blocks; from 744 the loaded page's
 * own boxes: the two balance cards, the payout chip row, the Transactions
 * heading and the transaction rows, each at the loaded size and edge.
 */
function EarningsSkeleton() {
  const t = useT();
  return (
    <div role="status" aria-busy="true" aria-label={t("Loading")}>
      <div className="flex flex-col gap-4 px-page pt-5 md:hidden">
        <div className="flex gap-3">
          <Bone className="h-[72px] flex-1 rounded-xl" />
          <Bone className="h-[72px] flex-1 rounded-xl" />
        </div>
        <Bone className="h-[108px] rounded-xl" />
        <Bone className="h-3.5 w-36 rounded-pill" />
        {[0, 1, 2].map((i) => (
          <Bone key={i} className="h-[60px] rounded-xl" />
        ))}
      </div>
      <div
        data-testid="earnings-skeleton-wide"
        className="hidden flex-col gap-4 px-page pb-8 pt-6 md:flex"
      >
        <div className="grid grid-cols-2 gap-4">
          {[0, 1].map((i) => (
            <div
              key={i}
              className="flex flex-col rounded-card border border-border p-5"
            >
              <LineBone line="h-[18px]" bone="h-3 w-20" />
              <LineBone line="h-[26px]" bone="h-5 w-32" />
              {i === 1 ? <LineBone line="h-4" bone="h-2.5 w-44" /> : null}
            </div>
          ))}
        </div>
        <Bone className="h-8 w-56 rounded-pill" />
        <div className="pt-4">
          <LineBone line="h-[26px]" bone="h-4 w-32" />
        </div>
        <div className="flex flex-col">
          {[0, 1, 2].map((i) => (
            <div key={i} className="flex min-h-[68px] items-center gap-3 py-2">
              <Bone className="size-10 shrink-0 rounded-pill" />
              <div className="flex min-w-0 flex-1 flex-col">
                <LineBone line="h-6" bone="h-3.5 w-40" />
                <LineBone line="h-[18px]" bone="h-3 w-56" />
              </div>
              <LineBone line="h-6" bone="h-3.5 w-20" />
            </div>
          ))}
        </div>
      </div>
    </div>
  );
}

export function EarningsPane() {
  const t = useT();
  const { account } = useAuth();
  const router = useRouter();
  const {
    earnings,
    loading,
    error,
    errorCode,
    payoutAccount,
    payoutRoute,
    connect,
    reload,
  } = useEarnings(account?.designer.enabled ? account.username : null);
  const money = moneyOptionsFor(
    earnings
      ? [earnings.currency, ...earnings.transactions.map((t) => t.currency)]
      : [],
  );
  const lapsed = payoutAccount?.kyc_state === "lapsed";
  const hasAccount = Boolean(payoutAccount?.provider_ref);
  const paid = payoutsAvailable(account);

  const viaStripe = payoutRoute === "stripe";
  const connectState = connect?.state ?? "none";

  const chip = viaStripe ? (
    <span
      data-testid="payout-status-chip"
      className="inline-flex h-8 items-center rounded-pill bg-text/5 px-3 text-caption font-medium text-text"
    >
      {
        {
          none: N_("Stripe Payouts Not Set Up"),
          pending: N_("Stripe Payouts Pending"),
          needs_info: N_("Stripe Needs More Information"),
          active: N_("Stripe Payouts Active"),
        }[connectState]
      }
    </span>
  ) : hasAccount ? (
    <span
      data-testid="payout-status-chip"
      className="inline-flex h-8 items-center rounded-pill bg-text/5 px-3 text-caption font-medium text-text"
    >
      {lapsed
        ? t("Payout Account Needs Checking")
        : `${payoutAccount?.bank_name} ••${payoutAccount?.account_last4}${
            payoutAccount?.kyc_state === "verified" ? " Verified" : " Pending"
          }`}
    </span>
  ) : null;

  return (
    <section
      aria-label={t("Earnings")}
      // From 744 the body (its last child) fills the pane, so an empty
      // Transactions list centres in the space left under its heading.
      className="flex min-w-0 flex-1 flex-col md:[&>div:last-child]:flex-1"
      data-testid="earnings-pane"
    >
      <PaneHeader
        title={t("Earnings")}
        onBack={() => router.push(SETTINGS_HOME)}
        hideBackOnWide
      />
      {loading ? (
        <EarningsSkeleton />
      ) : errorCode === "designer_profile_required" ? (
        <DesignerOnlyState
          icon={ChartNoAxesColumn}
          line={t(
            "Earnings are for designer profiles. Become a designer to start earning.",
          )}
          onBecome={() => router.push("/dashboard/settings/designer")}
        />
      ) : error || !earnings ? (
        <ErrorState
          fill
          title={t("Couldn't load earnings")}
          onRetry={() => void reload()}
        />
      ) : (
        <div className="flex flex-col gap-4 px-page pb-8 pt-5 md:pt-6">
          {lapsed ? (
            <div
              role="alert"
              data-testid="kyc-lapse-banner"
              className="flex items-start gap-3 border-b border-border py-3 text-body font-medium text-text"
            >
              <CircleAlert
                size={20}
                aria-hidden
                className="mt-0.5 shrink-0 text-warn"
              />

              {t(
                "Verify your payout account again. New requests are paused and payouts wait until you do.",
              )}
            </div>
          ) : null}
          <div className="grid grid-cols-2 gap-4 px-3 md:px-0">
            <div
              data-testid="balance-card"
              className="flex flex-col md:rounded-card md:border md:border-border md:p-5"
            >
              <span className="text-caption text-text-2">{t("Available")}</span>
              <span className="tnum font-display text-title font-bold text-text">
                {formatMoney(earnings.balance_cents, earnings.currency, money)}
              </span>
            </div>
            <div
              data-testid="pending-card"
              className="flex flex-col md:rounded-card md:border md:border-border md:p-5"
            >
              <span className="text-caption text-text-2">{t("Pending")}</span>
              <span className="tnum font-display text-title font-bold text-text">
                {formatMoney(earnings.pending_cents, earnings.currency, money)}
              </span>
              <span className="text-micro text-text-2">
                {t("Held until the shopper receives the order")}
              </span>
            </div>
          </div>
          {(earnings.frozen_cents ?? 0) > 0 ? (
            <p
              data-testid="frozen-note"
              className="px-3 text-body text-text-2 md:px-0"
            >
              {formatMoney(
                earnings.frozen_cents ?? 0,
                earnings.currency,
                money,
              )}{" "}
              {t("is frozen while support settles a dispute.")}
            </p>
          ) : null}
          <div className="flex flex-wrap items-center gap-3">
            {chip}
            {viaStripe ? (
              connectState === "active" ? null : (
                <Link
                  href={PAYOUT_HREF}
                  className="cursor-pointer text-body-lg font-semibold text-link hover:underline"
                >
                  {connectState === "none"
                    ? t("Set Up Payouts")
                    : connectState === "needs_info"
                      ? t("Update Details")
                      : t("Continue Setup")}
                </Link>
              )
            ) : lapsed ? (
              <Link
                href={PAYOUT_HREF}
                className="cursor-pointer text-body-lg font-semibold text-link hover:underline"
              >
                {t("Verify Now")}
              </Link>
            ) : hasAccount ? null : paid ? (
              <Link
                href={PAYOUT_HREF}
                className="cursor-pointer text-body-lg font-semibold text-link hover:underline"
              >
                {t("Add Payout Account")}
              </Link>
            ) : (
              <p
                data-testid="payouts-unavailable"
                className="text-body text-text-2"
              >
                {t(
                  "Payouts aren't available on this account, so its looks don't take requests.",
                )}
              </p>
            )}
          </div>
          <h2 className="px-3 pt-2 text-body-lg font-semibold text-text md:px-0 md:pt-4 md:font-display md:text-title">
            {t("Transactions")}
          </h2>
          {earnings.transactions.length === 0 ? (
            <div
              data-testid="earnings-empty"
              className="flex flex-col items-center gap-2 px-6 py-10 text-center md:flex-1 md:justify-center"
            >
              <span className="mb-2 grid size-16 place-items-center rounded-pill bg-accent-start/12 text-accent-start">
                <ChartNoAxesColumn size={28} aria-hidden />
              </span>
              <p className="font-display text-body-lg font-semibold text-text">
                {t("No earnings yet")}
              </p>
              <p className="max-w-64 text-body text-text-2">
                {paid
                  ? t("When a customer pays for an outfit, it shows here.")
                  : t(
                      "This account doesn't take requests, so no payments will show here.",
                    )}
              </p>
            </div>
          ) : (
            <ul
              data-testid="transactions-list"
              className="flex flex-col md:-mx-3"
            >
              {earnings.transactions.map((entry) => (
                <TransactionLine
                  key={entry.id}
                  entry={entry}
                  disambiguate={Boolean(money.disambiguate)}
                />
              ))}
            </ul>
          )}
        </div>
      )}
    </section>
  );
}
