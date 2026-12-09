"use client";

// Staff disputes: orders under dispute with the payment held on each, and the
// three ways support settles one — release the payout to the designer, refund
// the shopper in full, or refund part and release the rest. Staff only.
import { useState } from "react";
import { Shield } from "lucide-react";
import { useRouter } from "next/navigation";
import { useDisputes } from "@/controllers/use-disputes";
import type { DisputeOutcome, StaffDispute } from "@/models";
import { Button } from "@/components/ui/Button";
import { Input } from "@/components/ui/Input";
import { Sheet } from "@/components/ui/Sheet";
import { formatAgoPhrase, formatMoney, inputToMinor } from "@/lib/format";
import {
  AppPage,
  PageBody,
  PageHeader,
  PageState,
} from "@/components/dashboard/page-scaffold";
import { StatePanel } from "../safety/StatePanel";
import { Bone } from "../settings/PaneParts";
import { useToasts } from "../toast-context";
import { DISPUTE_REASONS } from "../orders/OrderDialogs";

const OPTIONS: { value: DisputeOutcome; title: string; line: string }[] = [
  {
    value: "delivered",
    title: "Release to the designer",
    line: "The shopper's payment goes to the designer less the 10% fee.",
  },
  {
    value: "refunded",
    title: "Refund in full",
    line: "The whole payment goes back to the shopper.",
  },
  {
    value: "partial_refund",
    title: "Refund in part",
    line: "Part goes back to the shopper and the rest to the designer.",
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
  const [outcome, setOutcome] = useState<DisputeOutcome>("delivered");
  const [amount, setAmount] = useState("");
  const [busy, setBusy] = useState(false);
  if (!dispute) {
    return (
      <Sheet
        open={false}
        onOpenChange={onClose}
        title="Settle Dispute"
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
      title="Settle Dispute"
      centered
      size="narrow"
    >
      <form
        className="flex flex-col gap-4"
        onSubmit={(e) => {
          e.preventDefault();
          if (!valid || busy) return;
          setBusy(true);
          onSettle(
            dispute,
            outcome,
            outcome === "partial_refund" ? typed! : undefined,
          ).finally(() => setBusy(false));
        }}
      >
        <p className="text-body text-text-2">
          Order {dispute.order_number} holds {money(dispute.amount_cents)}.
        </p>
        <div
          role="radiogroup"
          aria-label="How to settle"
          className="flex flex-col gap-2"
        >
          {OPTIONS.map((option) => (
            <button
              key={option.value}
              type="button"
              role="radio"
              aria-checked={outcome === option.value}
              onClick={() => setOutcome(option.value)}
              className={`flex cursor-pointer flex-col items-start gap-0.5 rounded-card border px-4 py-3 text-left transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent-start motion-reduce:transition-none ${
                outcome === option.value
                  ? "border-accent-start bg-accent-tint"
                  : "border-border"
              }`}
            >
              <span className="text-body font-semibold text-text">
                {option.title}
              </span>
              <span className="text-caption text-text-2">{option.line}</span>
            </button>
          ))}
        </div>
        {outcome === "partial_refund" ? (
          <Input
            kind="currency"
            currency={dispute.currency}
            aria-label="Refund to the shopper"
            placeholder="Amount to refund"
            value={amount}
            onChange={(e) => setAmount(e.target.value)}
            error={
              amount && !partOk
                ? `Enter more than 0 and less than ${money(dispute.amount_cents)}`
                : undefined
            }
          />
        ) : null}
        <p
          data-testid="settle-split"
          className="rounded-card bg-raised px-4 py-3 text-body text-text"
        >
          Shopper {money(shares.refund)} · Designer {money(shares.designer)} ·
          Fee {money(shares.fee)}
        </p>
        <footer className="flex gap-2">
          <Button kind="tonal" className="flex-1" onClick={onClose}>
            Cancel
          </Button>
          <Button
            kind="gradient-primary"
            type="submit"
            className="flex-1"
            disabled={!valid}
            loading={busy}
          >
            Settle
          </Button>
        </footer>
      </form>
    </Sheet>
  );
}

function DisputeRow({
  dispute,
  onSettle,
}: {
  dispute: StaffDispute;
  onSettle: () => void;
}) {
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
            <span
              data-testid="card-dispute-label"
              className="ml-2 inline-flex h-6 items-center rounded-pill bg-warn/15 px-2 align-middle text-micro font-semibold text-text"
            >
              Card dispute
            </span>
          ) : null}
        </span>
        <span className="text-caption text-text-2">
          {dispute.customer} bought from {dispute.designer} · opened by{" "}
          {dispute.disputed_by} {formatAgoPhrase(dispute.opened_at)}
        </span>
        <span className="text-body text-text">
          {dispute.reason === "card_dispute"
            ? "The card issuer disputed this payment"
            : reason}
        </span>
        {dispute.detail ? (
          <span className="text-body text-text-2">“{dispute.detail}”</span>
        ) : null}
        <span className="tnum text-caption text-text-2">
          Held {formatMoney(dispute.amount_cents, dispute.currency)} · fee{" "}
          {formatMoney(dispute.fee_cents, dispute.currency)}
          {dispute.chargeback === "open" &&
          (dispute.order_status ?? "disputed") === "disputed"
            ? " · the card issuer also disputes this payment"
            : ""}
        </span>
      </div>
      {dispute.order_status === undefined ||
      dispute.order_status === "disputed" ? (
        <Button kind="tonal" onClick={onSettle} className="md:shrink-0">
          Settle
        </Button>
      ) : (
        <span className="text-caption text-text-2 md:max-w-40 md:shrink-0">
          The card issuer decides this one
        </span>
      )}
    </li>
  );
}

function DisputesSkeleton() {
  return (
    <div role="status" aria-busy="true" aria-label="Loading">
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

export function DisputesView() {
  const { disputes, loading, error, forbidden, reload, settle } = useDisputes();
  const { showToast } = useToasts();
  const router = useRouter();
  const [settling, setSettling] = useState<StaffDispute | null>(null);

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
        message: `Dispute on ${dispute.order_number} settled.`,
      });
    } catch {
      showToast({ kind: "error", message: "Couldn't settle — try again." });
    }
  };

  const state = forbidden ? (
    <StatePanel
      kind="denied"
      icon={Shield}
      title="Disputes are for Apparule staff"
      body="Sign in with a staff account to settle disputes."
    />
  ) : error ? (
    <StatePanel
      kind="error"
      title="Couldn’t load the disputes"
      body="Check your connection and try again."
      actionLabel="Try Again"
      onAction={() => void reload()}
    />
  ) : !loading && disputes.length === 0 ? (
    <StatePanel
      kind="empty"
      title="No disputes open"
      body="Orders under dispute show up here."
    />
  ) : null;

  return (
    <AppPage>
      <PageHeader
        title="Disputes"
        back={{
          label: "Back",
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
            <ul aria-label="Disputes" className="px-4 md:px-0">
              {disputes.map((dispute) => (
                <DisputeRow
                  key={dispute.order_id}
                  dispute={dispute}
                  onSettle={() => setSettling(dispute)}
                />
              ))}
            </ul>
          )}
        </PageBody>
      )}
      <SettleSheet
        key={settling?.order_id ?? "none"}
        dispute={settling}
        onClose={() => setSettling(null)}
        onSettle={onSettle}
      />
    </AppPage>
  );
}
