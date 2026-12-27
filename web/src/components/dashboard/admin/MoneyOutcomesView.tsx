"use client";

// Staff money outcomes: every payment, payout or refund the money services
// could not settle alone, with its order, amount and age, and a resolve step
// that records what was done. Loading, empty, error and no-access states take
// the table's place. Staff only.
import { useState } from "react";
import { Shield } from "@/components/icons";
import { useRouter } from "next/navigation";
import { useMoneyOutcomes } from "@/controllers/use-money-outcomes";
import { ApiError } from "@/lib/api";
import type { StaffMoneyOutcome } from "@/models";
import { Button } from "@/components/ui/Button";
import { Input } from "@/components/ui/Input";
import { PagedFooter } from "@/components/ui/PagedFooter";
import { Sheet } from "@/components/ui/Sheet";
import { Bone } from "@/components/ui/Skeleton";
import { formatAgoPhrase, formatMoney } from "@/lib/format";
import {
  AppPage,
  PageBody,
  PageHeader,
  PageState,
} from "@/components/dashboard/page-scaffold";
import { StatePanel } from "@/components/dashboard/safety/StatePanel";
import { useToasts } from "@/components/dashboard/toast-context";
import { useT } from "@/i18n/I18nProvider";
import { N_, tNow } from "@/i18n/marker";
import { PillBadge } from "@/components/ui/StatusPill";

const NOTE_MAX = 500;

const KINDS: Record<string, string> = {
  mismatch: N_("Payment mismatch"),
  charge_rejected: N_("Charge rejected"),
  payout_failed: N_("Payout failed"),
  payout_released: N_("Payout sent"),
  refund_failed: N_("Refund failed"),
  ad_charge_rejected: N_("Ad charge rejected"),
  ad_refund_failed: N_("Ad refund failed"),
};

const ATTENTION: Record<string, string> = {
  refund_needed: N_("Refund owed"),
  not_applied: N_("Not applied"),
  transfer_pending: N_("Transfer not finished"),
};

function ResolveSheet({
  outcome,
  onClose,
  onResolve,
}: {
  outcome: StaffMoneyOutcome | null;
  onClose: () => void;
  onResolve: (o: StaffMoneyOutcome, note: string) => Promise<void>;
}) {
  const t = useT();
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const valid = note.trim().length > 0 && note.length <= NOTE_MAX;
  return (
    <Sheet
      open={outcome !== null}
      onOpenChange={(open) => {
        if (!open) onClose();
      }}
      title={t("Resolve Money Outcome")}
      centered
      size="narrow"
    >
      {outcome ? (
        <form
          className="flex flex-col gap-4"
          onSubmit={(e) => {
            e.preventDefault();
            if (!valid || busy) return;
            setBusy(true);
            onResolve(outcome, note.trim()).finally(() => setBusy(false));
          }}
        >
          <p className="text-body text-text-2">
            {outcome.order_number
              ? t("Order {orderNumber}", { orderNumber: outcome.order_number })
              : t("Ad campaign")}
            {" · "}
            {t(KINDS[outcome.kind] ?? outcome.kind)}
          </p>
          {outcome.kind === "payout_failed" ||
          (outcome.kind === "mismatch" &&
            outcome.reason === "transfer_failed") ? (
            <p className="text-body text-text-2">
              {t(
                "Resolve this only if the designer is being paid another way: Apparule stops trying to pay them. Resolve first, then pay.",
              )}
            </p>
          ) : null}
          <Input
            kind="textarea"
            aria-label={t("Resolution note")}
            placeholder={t("What did you settle with the provider?")}
            maxLength={NOTE_MAX}
            value={note}
            onChange={(e) => setNote(e.target.value)}
          />
          <footer className="flex gap-2">
            <Button
              kind="secondary"
              type="button"
              className="flex-1"
              onClick={onClose}
            >
              {t("Cancel")}
            </Button>
            <Button
              kind="primary"
              type="submit"
              className="flex-1"
              disabled={!valid}
              loading={busy}
            >
              {t("Resolve")}
            </Button>
          </footer>
        </form>
      ) : null}
    </Sheet>
  );
}

function ResendSheet({
  outcome,
  onClose,
  onResend,
}: {
  outcome: StaffMoneyOutcome | null;
  onClose: () => void;
  onResend: (o: StaffMoneyOutcome) => Promise<void>;
}) {
  const t = useT();
  const [busy, setBusy] = useState(false);
  return (
    <Sheet
      open={outcome !== null}
      onOpenChange={(open) => {
        if (!open) onClose();
      }}
      title={t("Resend Payout")}
      centered
      size="narrow"
    >
      {outcome ? (
        <div className="flex flex-col gap-4">
          <p className="text-body text-text-2">
            {outcome.order_number
              ? t("Order {orderNumber}", { orderNumber: outcome.order_number })
              : null}
            {" · "}
            {t(
              "Sends a new transfer for this payout. The failed attempt is reversed in the ledger first.",
            )}
          </p>
          <footer className="flex gap-2">
            <Button
              kind="secondary"
              type="button"
              className="flex-1"
              onClick={onClose}
            >
              {t("Cancel")}
            </Button>
            <Button
              kind="primary"
              type="button"
              className="flex-1"
              loading={busy}
              onClick={() => {
                if (busy) return;
                setBusy(true);
                onResend(outcome).finally(() => setBusy(false));
              }}
            >
              {t("Resend Payout")}
            </Button>
          </footer>
        </div>
      ) : null}
    </Sheet>
  );
}

function MoneySkeleton() {
  const t = useT();
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label={t("Loading")}
      data-testid="money-skeleton"
      className="flex flex-col px-page md:px-0"
    >
      {[0, 1, 2].map((i) => (
        <div
          key={i}
          className="flex items-center gap-4 border-b border-border py-4"
        >
          <div className="flex flex-1 flex-col gap-2">
            <Bone className="h-4 w-40 rounded-pill" />
            <Bone className="h-3 w-56 rounded-pill" />
          </div>
          <Bone className="h-4 w-20 rounded-pill" />
          <Bone className="h-11 w-24 rounded-pill" />
        </div>
      ))}
    </div>
  );
}

function MoneyRow({
  outcome,
  onResolve,
  onResend,
}: {
  outcome: StaffMoneyOutcome;
  onResolve: () => void;
  onResend: () => void;
}) {
  const t = useT();
  const flag = outcome.attention ? ATTENTION[outcome.attention] : undefined;
  return (
    <tr
      data-testid="money-row"
      className="border-b border-border align-top last:border-b-0"
    >
      <td className="py-4 pe-4">
        <span className="block text-body font-semibold text-text">
          {t(KINDS[outcome.kind] ?? outcome.kind)}
        </span>
        {flag ? (
          <PillBadge tone="warn" className="mt-1">
            {t(flag)}
          </PillBadge>
        ) : null}
        {outcome.check_provider_first ? (
          <PillBadge tone="warn" className="mt-1">
            {t("Check at the provider first")}
          </PillBadge>
        ) : null}
        {outcome.reason ? (
          <span className="block text-caption text-text-2">
            {outcome.reason}
          </span>
        ) : null}
      </td>
      <td className="py-4 pe-4 text-body text-text">
        {outcome.order_number ?? t("Ad campaign")}
      </td>
      <td className="tnum py-4 pe-4 text-body text-text">
        {outcome.amount_cents !== null && outcome.currency
          ? formatMoney(outcome.amount_cents, outcome.currency)
          : "—"}
      </td>
      <td className="py-4 pe-4 text-caption text-text-2">
        {formatAgoPhrase(outcome.created_at)}
      </td>
      <td className="py-4 text-end">
        <div className="flex justify-end gap-2">
          {outcome.can_resend ? (
            <Button kind="primary" onClick={onResend}>
              {t("Resend Payout")}
            </Button>
          ) : null}
          <Button kind="secondary" onClick={onResolve}>
            {t("Resolve")}
          </Button>
        </div>
      </td>
    </tr>
  );
}

export function MoneyOutcomesView() {
  const t = useT();
  const {
    outcomes,
    loading,
    error,
    forbidden,
    reload,
    resolve,
    resend,
    drop,
    more,
  } = useMoneyOutcomes();
  const { showToast } = useToasts();
  const router = useRouter();
  const [resolving, setResolving] = useState<StaffMoneyOutcome | null>(null);
  const [resending, setResending] = useState<StaffMoneyOutcome | null>(null);

  const onResend = async (outcome: StaffMoneyOutcome) => {
    try {
      await resend(outcome.id);
      setResending(null);
      showToast({ kind: "success", message: tNow("Payout resent.") });
    } catch (e) {
      if (e instanceof ApiError && e.code === "payout_not_failed") {
        // A double click, or someone else resent it: the list is stale.
        setResending(null);
        void reload();
        return;
      }
      showToast({
        kind: "error",
        message:
          e instanceof ApiError && e.code === "payout_ask_pending"
            ? tNow(
                "Apparule just tried to pay this and has no answer yet. Try again later.",
              )
            : tNow("Couldn’t resend the payout — try again."),
      });
    }
  };

  const onResolve = async (outcome: StaffMoneyOutcome, note: string) => {
    try {
      await resolve(outcome.id, note);
      setResolving(null);
      showToast({
        kind: "success",
        message: tNow("Money outcome resolved."),
      });
    } catch (e) {
      if (e instanceof ApiError && e.code === "already_resolved") {
        drop(outcome.id);
        setResolving(null);
        showToast({
          kind: "error",
          message: tNow("Someone already resolved this one."),
        });
        return;
      }
      showToast({
        kind: "error",
        message:
          e instanceof ApiError && e.code === "payout_ask_pending"
            ? tNow(
                "Apparule just tried to pay this and has no answer yet. Try again later.",
              )
            : tNow("Couldn’t resolve — try again."),
      });
    }
  };

  const state = forbidden ? (
    <StatePanel
      kind="denied"
      icon={Shield}
      title={t("Money outcomes are for Apparule staff")}
      body={t("Sign in with a staff account to resolve money outcomes.")}
    />
  ) : error ? (
    <StatePanel
      kind="error"
      title={t("Couldn’t load the money outcomes")}
      body={t("Check your connection and try again.")}
      actionLabel={t("Try Again")}
      onAction={() => void reload()}
    />
  ) : !loading && outcomes.length === 0 ? (
    <StatePanel
      kind="empty"
      title={t("Nothing needs a person")}
      body={t("Money outcomes staff must settle show up here.")}
    />
  ) : null;

  return (
    <AppPage>
      <PageHeader
        title={t("Money Outcomes")}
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
            <MoneySkeleton />
          ) : (
            <div className="overflow-x-auto px-page md:px-0">
              <table
                aria-label={t("Money outcomes")}
                className="w-full min-w-[34rem] border-collapse text-start"
              >
                <thead>
                  <tr className="border-b border-border text-caption text-text-2">
                    <th
                      scope="col"
                      className="py-2 pe-4 text-start font-normal"
                    >
                      {t("Kind")}
                    </th>
                    <th
                      scope="col"
                      className="py-2 pe-4 text-start font-normal"
                    >
                      {t("Order")}
                    </th>
                    <th
                      scope="col"
                      className="py-2 pe-4 text-start font-normal"
                    >
                      {t("Amount")}
                    </th>
                    <th
                      scope="col"
                      className="py-2 pe-4 text-start font-normal"
                    >
                      {t("Age")}
                    </th>
                    <th scope="col" className="py-2" />
                  </tr>
                </thead>
                <tbody>
                  {outcomes.map((outcome) => (
                    <MoneyRow
                      key={outcome.id}
                      outcome={outcome}
                      onResolve={() => setResolving(outcome)}
                      onResend={() => setResending(outcome)}
                    />
                  ))}
                </tbody>
              </table>
            </div>
          )}
          {loading ? null : (
            <PagedFooter
              hasMore={more.hasMore}
              loading={more.loadingMore}
              failed={more.loadMoreFailed}
              onLoadMore={more.loadMore}
              count={outcomes.length}
              skeleton={<MoneySkeleton />}
              testId="money-footer"
            />
          )}
        </PageBody>
      )}
      <ResendSheet
        key={`resend-${resending?.id ?? "none"}`}
        outcome={resending}
        onClose={() => setResending(null)}
        onResend={onResend}
      />
      <ResolveSheet
        key={resolving?.id ?? "none"}
        outcome={resolving}
        onClose={() => setResolving(null)}
        onResolve={onResolve}
      />
    </AppPage>
  );
}
