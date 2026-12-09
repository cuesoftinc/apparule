"use client";

// Order action dialogs, centred cards (Figma Web 06 · Decline Request):
// quote (price + due date, due_at ≥ today+1), decline-with-reason (reason
// required — flows/designer.md §2), mark shipped (tracking optional) and the
// generic confirm (cancel, reject quote, confirm delivery).
import { useState } from "react";
import type { DeclineReason, DisputeReason } from "@/models";
import { Button } from "@/components/ui/Button";
import { DateInput, minDueDate } from "@/components/ui/DateInput";
import { Input } from "@/components/ui/Input";
import { Select } from "@/components/ui/Select";
import { Sheet } from "@/components/ui/Sheet";
import {
  LineField,
  lineInputClass,
} from "@/components/dashboard/settings/PaneParts";
import { inputToMinor, minorToInput } from "@/lib/format";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

interface DialogProps<T> {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  onSubmit: (value: T) => Promise<void>;
}

export const DECLINE_REASONS: { value: DeclineReason; label: string }[] = [
  { value: "workload", label: N_("Fully booked right now") },
  { value: "out_of_specialty", label: N_("Outside my specialty") },
  { value: "budget_too_low", label: N_("Budget too low") },
  { value: "timeline_too_tight", label: N_("Timeline too tight") },
  { value: "other", label: N_("Other") },
];

export const DISPUTE_REASONS: { value: DisputeReason; label: string }[] = [
  { value: "not_received", label: N_("Order not received") },
  { value: "not_as_described", label: N_("Not as described") },
  { value: "size_wrong", label: N_("Outfit does not match my measurements") },
  { value: "other", label: N_("Other") },
];

export function QuoteDialog({
  open,
  onOpenChange,
  onSubmit,
  initialQuoteCents,
  currency,
}: DialogProps<{ quoteCents: number; dueAt: string }> & {
  initialQuoteCents?: number | null;
  currency: string;
}) {
  const t = useT();
  const [amount, setAmount] = useState(
    initialQuoteCents ? minorToInput(initialQuoteCents, currency) : "",
  );
  const [dueAt, setDueAt] = useState<Date | null>(null);
  const [busy, setBusy] = useState(false);
  const quoteCents = inputToMinor(amount, currency);
  const valid = quoteCents !== null && quoteCents > 0 && dueAt !== null;

  return (
    <Sheet
      open={open}
      onOpenChange={onOpenChange}
      title={t("Send Quote")}
      centered
      size="narrow"
    >
      <form
        className="flex flex-col gap-4"
        onSubmit={(e) => {
          e.preventDefault();
          if (!valid || !dueAt) return;
          setBusy(true);
          onSubmit({
            quoteCents: quoteCents!,
            dueAt: dueAt.toISOString().slice(0, 10),
          }).finally(() => setBusy(false));
        }}
      >
        <LineField label={t("Price")}>
          {({ id }) => (
            <Input
              id={id}
              kind="currency"
              currency={currency}
              aria-label={t("Quote amount")}
              placeholder="45,000"
              value={amount}
              onChange={(e) => setAmount(e.target.value)}
            />
          )}
        </LineField>
        <LineField label={t("Due date")} helper={t("At least tomorrow")}>
          {() => (
            <DateInput
              aria-label={t("Due date")}
              value={dueAt}
              onChange={setDueAt}
              minDate={minDueDate()}
            />
          )}
        </LineField>
        <footer className="flex gap-2">
          <Button
            kind="tonal"
            className="flex-1"
            onClick={() => onOpenChange(false)}
          >
            {t("Cancel")}
          </Button>
          <Button
            kind="gradient-primary"
            type="submit"
            className="flex-1"
            disabled={!valid}
            loading={busy}
          >
            {t("Send Quote")}
          </Button>
        </footer>
      </form>
    </Sheet>
  );
}

export function DeclineDialog({
  open,
  onOpenChange,
  onSubmit,
}: DialogProps<{ reason: DeclineReason; note: string }>) {
  const t = useT();
  const [reason, setReason] = useState<DeclineReason | undefined>();
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);

  return (
    <Sheet
      open={open}
      onOpenChange={onOpenChange}
      title={t("Decline Request")}
      centered
      size="narrow"
    >
      <form
        className="flex flex-col gap-3"
        onSubmit={(e) => {
          e.preventDefault();
          if (!reason) return;
          setBusy(true);
          onSubmit({ reason, note }).finally(() => setBusy(false));
        }}
      >
        <LineField label={t("Reason")}>
          {() => (
            <Select
              variant="line"
              aria-label={t("Decline reason")}
              placeholder={t("Why are you declining?")}
              options={DECLINE_REASONS}
              value={reason}
              onValueChange={(v) => setReason(v as DeclineReason)}
            />
          )}
        </LineField>
        <LineField
          label={t("Note (optional)")}
          helper={t("The customer sees this with the reason.")}
        >
          {({ id, describedBy }) => (
            <input
              id={id}
              aria-describedby={describedBy}
              maxLength={500}
              placeholder={t("Add a note")}
              value={note}
              onChange={(e) => setNote(e.target.value)}
              className={lineInputClass()}
            />
          )}
        </LineField>
        <footer className="flex gap-2 pt-1">
          <Button
            kind="tonal"
            className="flex-1"
            onClick={() => onOpenChange(false)}
          >
            {t("Cancel")}
          </Button>
          <Button
            kind="destructive"
            type="submit"
            className="flex-1"
            disabled={!reason}
            loading={busy}
          >
            {t("Decline Request")}
          </Button>
        </footer>
      </form>
    </Sheet>
  );
}

export function ShipDialog({
  open,
  onOpenChange,
  onSubmit,
}: DialogProps<{ tracking: string }>) {
  const t = useT();
  const [tracking, setTracking] = useState("");
  const [busy, setBusy] = useState(false);

  return (
    <Sheet
      open={open}
      onOpenChange={onOpenChange}
      title={t("Mark Shipped")}
      centered
      size="narrow"
    >
      <form
        className="flex flex-col gap-3"
        onSubmit={(e) => {
          e.preventDefault();
          setBusy(true);
          onSubmit({ tracking: tracking.trim() }).finally(() => setBusy(false));
        }}
      >
        <LineField label={t("Tracking number (optional)")}>
          {({ id }) => (
            <input
              id={id}
              placeholder={t("GIG-0000-LAG")}
              value={tracking}
              onChange={(e) => setTracking(e.target.value)}
              className={lineInputClass()}
            />
          )}
        </LineField>
        <footer className="flex gap-2 pt-1">
          <Button
            kind="tonal"
            className="flex-1"
            onClick={() => onOpenChange(false)}
          >
            {t("Cancel")}
          </Button>
          <Button
            kind="gradient-primary"
            type="submit"
            className="flex-1"
            loading={busy}
          >
            {t("Mark Shipped")}
          </Button>
        </footer>
      </form>
    </Sheet>
  );
}

export function ConfirmDialog({
  open,
  onOpenChange,
  title,
  body,
  confirmLabel,
  destructive = false,
  onConfirm,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  title: string;
  body: string;
  confirmLabel: string;
  destructive?: boolean;
  onConfirm: () => Promise<void>;
}) {
  const t = useT();
  const [busy, setBusy] = useState(false);
  return (
    <Sheet
      open={open}
      onOpenChange={onOpenChange}
      title={title}
      centered
      size="narrow"
    >
      <div className="flex flex-col gap-4">
        <p className="text-body text-text-2">{body}</p>
        <footer className="flex gap-2">
          <Button
            kind="tonal"
            className="flex-1"
            onClick={() => onOpenChange(false)}
          >
            {t("Cancel")}
          </Button>
          <Button
            kind={destructive ? "destructive" : "gradient-primary"}
            className="flex-1"
            loading={busy}
            onClick={() => {
              setBusy(true);
              onConfirm().finally(() => setBusy(false));
            }}
          >
            {confirmLabel}
          </Button>
        </footer>
      </div>
    </Sheet>
  );
}
