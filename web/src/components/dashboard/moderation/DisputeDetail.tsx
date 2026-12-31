"use client";

// A dispute as staff read it: the order, the measurements it was made to, the
// thread between the shopper and the designer, and a box to write into the
// thread. Opening it is kept in the audit trail. Staff only.
import { useState } from "react";
import { useDisputeDetail } from "@/controllers/use-dispute-detail";
import type { CommissionRequest, StaffDispute, ThreadMessage } from "@/models";
import { Button } from "@/components/ui/Button";
import { Input } from "@/components/ui/Input";
import {
  LessCertainDot,
  LessCertainNote,
} from "@/components/ui/AccuracyDisclaimer";
import { Sheet } from "@/components/ui/Sheet";
import { Bone } from "@/components/ui/Skeleton";
import { formatAgoPhrase, formatMoney } from "@/lib/format";
import { useT } from "@/i18n/I18nProvider";
import { tNow } from "@/i18n/marker";
import { useToasts } from "../toast-context";
import { DISPUTE_REASONS } from "../orders/OrderDialogs";
import { joinPlace } from "@/lib/format";

const BODY_MAX = 1000;

function authorOf(order: CommissionRequest, m: ThreadMessage): string {
  if (m.staff) return tNow("Support");
  if (m.author_id === order.customer.id) return order.customer.username;
  if (m.author_id === order.designer.id) return order.designer.username;
  return m.author_id;
}

function Detail({
  dispute,
  onSettle,
}: {
  dispute: StaffDispute;
  onSettle: () => void;
}) {
  const t = useT();
  const { order, messages, loading, error, retry, send } = useDisputeDetail(
    dispute.order_id,
  );
  const { showToast } = useToasts();
  const [text, setText] = useState("");
  const [busy, setBusy] = useState(false);
  const open =
    dispute.order_status === undefined || dispute.order_status === "disputed";

  if (loading) {
    return (
      <div
        role="status"
        aria-busy="true"
        aria-label={t("Loading")}
        data-testid="dispute-detail-skeleton"
        className="flex flex-col gap-3"
      >
        <Bone className="h-5 w-48 rounded-pill" />
        <Bone className="h-4 w-64 rounded-pill" />
        <Bone className="h-24 w-full rounded-card" />
      </div>
    );
  }
  if (error || !order) {
    return (
      <div className="flex flex-col items-start gap-3">
        <p className="text-body text-text-2">{t("Couldn’t load this order")}</p>
        <Button kind="secondary" onClick={retry}>
          {t("Try Again")}
        </Button>
      </div>
    );
  }
  const reason =
    DISPUTE_REASONS.find((r) => r.value === dispute.reason)?.label ??
    dispute.reason;
  const trimmed = text.trim();
  const valid = trimmed.length > 0 && text.length <= BODY_MAX;
  return (
    <div className="flex flex-col gap-4">
      <section className="flex flex-col gap-1">
        <h3 className="text-body font-semibold text-text">
          {order.order_number} · {order.post.caption}
        </h3>
        <p className="text-caption text-text-2">
          {t("{customer} bought from {designer} · opened by {by} {ago}", {
            customer: order.customer.username,
            designer: order.designer.username,
            by: dispute.disputed_by,
            ago: formatAgoPhrase(dispute.opened_at),
          })}
        </p>
        <p className="text-body text-text">{reason}</p>
        {dispute.detail ? (
          <p className="text-body text-text-2">“{dispute.detail}”</p>
        ) : null}
        <p className="tnum text-caption text-text-2">
          {t("Held {amount} · fee {fee}", {
            amount: formatMoney(dispute.amount_cents, dispute.currency),
            fee: formatMoney(dispute.fee_cents, dispute.currency),
          })}
        </p>
      </section>
      <section aria-label={t("Measurements")} className="flex flex-col gap-1">
        <h4 className="text-caption font-semibold text-text-2">
          {t("Measurements")}
        </h4>
        <LessCertainNote values={order.snapshot.values.measurements} />
        <dl
          data-testid="dispute-measurements"
          className="grid grid-cols-2 gap-2 text-body text-text"
        >
          {order.snapshot.values.measurements.map((m) => (
            <div key={m.name} className="flex justify-between gap-2">
              <dt className="text-text-2">{m.name}</dt>
              <dd className="tnum flex gap-2">
                {m.less_certain ? <LessCertainDot /> : null}
                {m.value_cm} cm
              </dd>
            </div>
          ))}
        </dl>
      </section>
      <section aria-label={t("Delivery")} className="flex flex-col gap-1">
        <h4 className="text-caption font-semibold text-text-2">
          {t("Delivery")}
        </h4>
        <p className="text-body text-text">
          {joinPlace([
            order.delivery.city,
            order.delivery.state,
            order.delivery.country,
          ])}
        </p>
      </section>
      <section
        aria-label={t("Thread")}
        className="flex flex-col gap-2"
        data-testid="dispute-thread"
      >
        <h4 className="text-caption font-semibold text-text-2">
          {t("Thread")}
        </h4>
        {messages.length === 0 ? (
          <p className="text-body text-text-2">{t("No messages yet.")}</p>
        ) : (
          <ul className="flex flex-col gap-2">
            {messages.map((m) => (
              <li
                key={m.id}
                data-staff={m.staff ? "true" : undefined}
                className={`flex flex-col rounded-card px-3 py-2 ${
                  m.staff ? "bg-accent-tint" : "bg-raised"
                }`}
              >
                <span className="text-caption text-text-2">
                  {authorOf(order, m)} · {formatAgoPhrase(m.created_at)}
                </span>
                {m.body ? (
                  <span className="text-body text-text">{m.body}</span>
                ) : null}
              </li>
            ))}
          </ul>
        )}
        {open ? (
          <form
            className="flex flex-col gap-2"
            onSubmit={(e) => {
              e.preventDefault();
              if (!valid || busy) return;
              setBusy(true);
              send(trimmed)
                .then(
                  () => setText(""),
                  () =>
                    showToast({
                      kind: "error",
                      message: tNow("Couldn’t send — try again."),
                    }),
                )
                .finally(() => setBusy(false));
            }}
          >
            <Input
              kind="textarea"
              aria-label={t("Message")}
              placeholder={t("Write to the shopper and the designer")}
              maxLength={BODY_MAX}
              value={text}
              onChange={(e) => setText(e.target.value)}
            />
            <Button
              kind="secondary"
              type="submit"
              disabled={!valid}
              loading={busy}
              className="self-end"
            >
              {t("Send")}
            </Button>
          </form>
        ) : null}
      </section>
      <p className="text-caption text-text-2">
        {t("Opening this order is kept in the audit trail.")}
      </p>
      {open ? (
        <Button kind="primary" onClick={onSettle}>
          {t("Settle")}
        </Button>
      ) : null}
    </div>
  );
}

export function DisputeDetail({
  dispute,
  onClose,
  onSettle,
}: {
  dispute: StaffDispute | null;
  onClose: () => void;
  onSettle: (d: StaffDispute) => void;
}) {
  const t = useT();
  return (
    <Sheet
      open={dispute !== null}
      onOpenChange={(open) => {
        if (!open) onClose();
      }}
      title={t("Dispute Details")}
      centered
    >
      {dispute ? (
        <Detail
          key={dispute.order_id}
          dispute={dispute}
          onSettle={() => onSettle(dispute)}
        />
      ) : null}
    </Sheet>
  );
}
