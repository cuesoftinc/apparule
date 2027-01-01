"use client";

// Staff disputes: orders under dispute with the payment held on each, and the
// three ways support settles one — release the payout to the designer, refund
// the shopper in full, or refund part and release the rest. Staff only.
import { Pressable } from "@/components/ui/Pressable";
import { useState } from "react";
import { Shield } from "@/components/icons";
import { useRouter } from "next/navigation";
import { useDisputes } from "@/controllers/use-disputes";
import type { DisputeOutcome, StaffDispute } from "@/models";
import { Button } from "@/components/ui/Button";
import { Input } from "@/components/ui/Input";
import { PagedFooter } from "@/components/ui/PagedFooter";
import { Sheet } from "@/components/ui/Sheet";
import { formatAgoPhrase, formatMoney, inputToMinor } from "@/lib/format";
import {
  AppPage,
  PageBody,
  PageHeader,
  PageState,
} from "@/components/dashboard/page-scaffold";
import { StatePanel } from "../safety/StatePanel";
import { DisputeDetail } from "./DisputeDetail";
import { Bone } from "@/components/ui/Skeleton";
import { useToasts } from "../toast-context";
import { DISPUTE_REASONS } from "../orders/OrderDialogs";
import { useT } from "@/i18n/I18nProvider";
import { ApiError } from "@/lib/api";
import { N_ } from "@/i18n/marker";
import { tNow } from "@/i18n/marker";
import { PillBadge } from "@/components/ui/StatusPill";

const OPTIONS: { value: DisputeOutcome; title: string; line: string }[] = [
  {
    value: "delivered",
    title: N_("Release to the designer"),
    line: N_("The shopper's payment goes to the designer less the 10% fee."),
  },
  {
    value: "refunded",
    title: N_("Refund in full"),
    line: N_("The whole payment goes back to the shopper."),
  },
  {
    value: "partial_refund",
    title: N_("Refund in part"),
    line: N_("Part goes back to the shopper and the rest to the designer."),
  },
];

/** What each side gets from a settlement, in minor units. */
export function split(
  dispute: Pick<StaffDispute, "amount_cents">,
  outcome: DisputeOutcome,
  refundCents: number,
) {
  const amount = dispute.amount_cents;
  const refund =
    outcome === "refunded" ? amount : outcome === "delivered" ? 0 : refundCents;
  const rest = amount - refund;
  const fee = Math.round(rest * 0.1);
  return { refund, designer: rest - fee, fee };
}

function SettleSheet({
  dispute,
  onClose,
  onSettle,
}: {
  dispute: StaffDispute | null;
  onClose: () => void;
  onSettle: (
    d: StaffDispute,
    outcome: DisputeOutcome,
    refundCents?: number,
  ) => Promise<void>;
}) {
  const t = useT();
  const [outcome, setOutcome] = useState<DisputeOutcome>("delivered");
  const [amount, setAmount] = useState("");
  const [busy, setBusy] = useState(false);
  const [confirming, setConfirming] = useState(false);
  if (!dispute) {
    return (
      <Sheet
        open={false}
        onOpenChange={onClose}
        title={t("Settle Dispute")}
        centered
      >
        {null}
      </Sheet>
    );
  }
  const typed = inputToMinor(amount, dispute.currency);
  const partOk = typed !== null && typed > 0 && typed < dispute.amount_cents;
  const valid = outcome !== "partial_refund" || partOk;
  const money = (cents: number) => formatMoney(cents, dispute.currency);
  const shares = split(dispute, outcome, partOk ? typed : 0);
  return (
    <Sheet
      open
      onOpenChange={(open) => {
        if (!open) onClose();
      }}
      title={t("Settle Dispute")}
      centered
      size="narrow"
    >
      <form
        className="flex flex-col gap-4"
        onSubmit={(e) => {
          e.preventDefault();
          if (!valid || busy) return;
          if (!confirming) {
            setConfirming(true);
            return;
          }
          setBusy(true);
          onSettle(
            dispute,
            outcome,
            outcome === "partial_refund" ? typed! : undefined,
          ).finally(() => setBusy(false));
        }}
      >
        <p className="text-body text-text-2">
          {t("Order {orderNumber} holds {money}.", {
            orderNumber: dispute.order_number,
            money: money(dispute.amount_cents),
          })}
        </p>
        {confirming ? null : (
          <div
            role="radiogroup"
            aria-label={t("How to settle")}
            className="flex flex-col gap-2"
          >
            {OPTIONS.map((option) => (
              <Pressable
                key={option.value}
                type="button"
                role="radio"
                aria-checked={outcome === option.value}
                onClick={() => setOutcome(option.value)}
                className={`flex cursor-pointer flex-col items-start gap-0.5 rounded-card border px-page py-3 text-start transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent-start motion-reduce:transition-none ${
                  outcome === option.value
                    ? "border-accent-start bg-accent-tint"
                    : "border-border"
                }`}
              >
                <span className="text-body font-semibold text-text">
                  {option.title}
                </span>
                <span className="text-caption text-text-2">{option.line}</span>
              </Pressable>
            ))}
          </div>
        )}
        {!confirming && outcome === "partial_refund" ? (
          <Input
            kind="currency"
            currency={dispute.currency}
            aria-label={t("Refund to the shopper")}
            placeholder={t("Amount to refund")}
            value={amount}
            onChange={(e) => setAmount(e.target.value)}
            error={
              amount && !partOk
                ? t("Enter more than 0 and less than {money}", {
                    money: money(dispute.amount_cents),
                  })
                : undefined
            }
          />
        ) : null}
        <p
          data-testid="settle-split"
          className="rounded-card bg-raised px-page py-3 text-body text-text"
        >
          {t("Shopper {money} · Designer {money2} · Fee {money3}", {
            money: money(shares.refund),
            money2: money(shares.designer),
            money3: money(shares.fee),
          })}
        </p>
        {confirming ? (
          <p data-testid="settle-confirm" className="text-body text-text">
            {t("This cannot be undone. Settle order {orderNumber} this way?", {
              orderNumber: dispute.order_number,
            })}
          </p>
        ) : null}
        <footer className="flex gap-2">
          <Button
            kind="secondary"
            type="button"
            className="flex-1"
            onClick={confirming ? () => setConfirming(false) : onClose}
          >
            {confirming ? t("Back") : t("Cancel")}
          </Button>
          <Button
            kind="primary"
            type="submit"
            className="flex-1"
            disabled={!valid}
            loading={busy}
          >
            {confirming ? t("Settle") : t("Continue")}
          </Button>
        </footer>
      </form>
    </Sheet>
  );
}

function DisputeRow({
  dispute,
  onOpen,
  onSettle,
}: {
  dispute: StaffDispute;
  onOpen: () => void;
  onSettle: () => void;
}) {
  const t = useT();
  const reason =
    DISPUTE_REASONS.find((r) => r.value === dispute.reason)?.label ??
    dispute.reason;
  return (
    <li
      data-testid="dispute-row"
      className="flex flex-col gap-2 border-b border-border py-4 last:border-b-0 md:flex-row md:items-start md:gap-4"
    >
      <div className="flex min-w-0 flex-1 flex-col gap-1">
        <span className="text-body font-semibold text-text">
          {dispute.order_number} · {dispute.post_caption}
          {dispute.chargeback === "open" ? (
            <PillBadge
              data-testid="card-dispute-label"
              tone="warn"
              className="ms-2 align-middle"
            >
              {t("Card dispute")}
            </PillBadge>
          ) : null}
        </span>
        <span className="text-caption text-text-2">
          {t("{customer} bought from {designer} · opened by {by} {ago}", {
            customer: dispute.customer,
            designer: dispute.designer,
            by: dispute.disputed_by,
            ago: formatAgoPhrase(dispute.opened_at),
          })}
        </span>
        <span className="text-body text-text">
          {dispute.reason === "card_dispute"
            ? t("The card issuer disputed this payment")
            : reason}
        </span>
        {dispute.detail ? (
          <span className="text-body text-text-2">“{dispute.detail}”</span>
        ) : null}
        <span className="tnum text-caption text-text-2">
          {t("Held {amount} · fee {fee}", {
            amount: formatMoney(dispute.amount_cents, dispute.currency),
            fee: formatMoney(dispute.fee_cents, dispute.currency),
          })}
          {dispute.chargeback === "open" &&
          (dispute.order_status ?? "disputed") === "disputed"
            ? ` · ${t("the card issuer also disputes this payment")}`
            : ""}
        </span>
      </div>
      <div className="flex items-center gap-2 md:shrink-0">
        <Button kind="secondary" onClick={onOpen}>
          {t("Details")}
        </Button>
        {dispute.order_status === undefined ||
        dispute.order_status === "disputed" ? (
          <Button kind="secondary" onClick={onSettle}>
            {t("Settle")}
          </Button>
        ) : (
          <span className="text-caption text-text-2 md:max-w-40">
            {t("The card issuer decides this one")}
          </span>
        )}
      </div>
    </li>
  );
}

function DisputesSkeleton() {
  const t = useT();
  return (
    <div role="status" aria-busy="true" aria-label={t("Loading")}>
      {[0, 1, 2].map((i) => (
        <div
          key={i}
          className="flex flex-col gap-2 border-b border-border py-4 md:flex-row md:items-start md:gap-4"
        >
          <div className="flex flex-1 flex-col gap-2">
            <Bone className="h-4 w-56 rounded-pill" />
            <Bone className="h-3 w-72 rounded-pill" />
            <Bone className="h-3.5 w-40 rounded-pill" />
            <Bone className="h-3 w-48 rounded-pill" />
          </div>
          <Bone className="h-11 w-24 rounded-pill" />
        </div>
      ))}
    </div>
  );
}

/** Why the server refuses a refund in part. */
const SETTLE_REFUSED: Record<string, string> = {
  full_refund_only: N_(
    "This order was paid before 25 January 2027. Refund it in full or release it.",
  ),
  paid_time_unknown: N_(
    "We can't tell when this order was paid. Refund it in full or release it.",
  ),
};

export function DisputesView() {
  const t = useT();
  const { disputes, loading, error, forbidden, reload, settle, more } =
    useDisputes();
  const { showToast } = useToasts();
  const router = useRouter();
  const [settling, setSettling] = useState<StaffDispute | null>(null);
  const [viewing, setViewing] = useState<StaffDispute | null>(null);

  const onSettle = async (
    dispute: StaffDispute,
    outcome: DisputeOutcome,
    refundCents?: number,
  ) => {
    try {
      await settle(dispute.order_id, outcome, refundCents);
      setSettling(null);
      showToast({
        kind: "success",
        message: tNow("Dispute on {orderNumber} settled.", {
          orderNumber: dispute.order_number,
        }),
      });
    } catch (error) {
      const code = error instanceof ApiError ? error.code : "";
      showToast({
        kind: "error",
        message: SETTLE_REFUSED[code] ?? N_("Couldn't settle — try again."),
      });
    }
  };

  const state = forbidden ? (
    <StatePanel
      kind="denied"
      icon={Shield}
      title={t("Disputes are for Apparule staff")}
      body={t("Sign in with a staff account to settle disputes.")}
    />
  ) : error ? (
    <StatePanel
      kind="error"
      title={t("Couldn’t load the disputes")}
      body={t("Check your connection and try again.")}
      actionLabel={t("Try Again")}
      onAction={() => void reload()}
    />
  ) : !loading && disputes.length === 0 ? (
    <StatePanel
      kind="empty"
      title={t("No disputes open")}
      body={t("Orders under dispute show up here.")}
    />
  ) : null;

  return (
    <AppPage>
      <PageHeader
        title={t("Disputes")}
        back={{
          label: N_("Back"),
          onBack: () => router.push("/dashboard/admin/moderation"),
        }}
      />
      {state && !loading ? (
        <PageState>{state}</PageState>
      ) : (
        <PageBody>
          {loading ? (
            <DisputesSkeleton />
          ) : (
            <ul aria-label={t("Disputes")} className="px-page md:px-0">
              {disputes.map((dispute) => (
                <DisputeRow
                  key={dispute.order_id}
                  dispute={dispute}
                  onOpen={() => setViewing(dispute)}
                  onSettle={() => setSettling(dispute)}
                />
              ))}
            </ul>
          )}
          {loading ? null : (
            <PagedFooter
              hasMore={more.hasMore}
              loading={more.loadingMore}
              failed={more.loadMoreFailed}
              onLoadMore={more.loadMore}
              count={disputes.length}
              skeleton={<DisputesSkeleton />}
              testId="disputes-footer"
            />
          )}
        </PageBody>
      )}
      <DisputeDetail
        dispute={viewing}
        onClose={() => setViewing(null)}
        onSettle={(d) => {
          setViewing(null);
          setSettling(d);
        }}
      />
      <SettleSheet
        key={settling?.order_id ?? "none"}
        dispute={settling}
        onClose={() => setSettling(null)}
        onSettle={onSettle}
      />
    </AppPage>
  );
}
