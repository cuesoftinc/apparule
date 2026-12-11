"use client";

// Pieces the wholesale order and sample screens share: the state pill, the
// words for a refusal, and the note sheet the decisions ask through.
import { useState } from "react";
import clsx from "clsx";
import { ApiError } from "@/lib/api";
import { formatMoney } from "@/lib/format";
import { belowMinimumOf } from "@/controllers/use-wholesale-orders";
import { Button } from "@/components/ui/Button";
import { Input } from "@/components/ui/Input";
import { Sheet } from "@/components/ui/Sheet";
import { useT } from "@/i18n/I18nProvider";
import { N_, tNow } from "@/i18n/marker";
import type { OrderState, SampleState } from "@/models/entities/trade";

/** The sizes a buyer picks from; the API takes any label. */
export const SIZE_LABELS = ["XS", "S", "M", "L", "XL", "XXL"] as const;

export const WHOLESALE_PATH = "/dashboard/wholesale";

const STATE_LABEL: Record<OrderState | SampleState, string> = {
  requested: N_("Requested"),
  accepted: N_("Accepted"),
  approved: N_("Approved"),
  shipped: N_("Shipped"),
  fulfilled: N_("Fulfilled"),
  declined: N_("Declined"),
  cancelled: N_("Cancelled"),
};

const STATE_TONE: Record<OrderState | SampleState, string> = {
  requested: "bg-raised text-text-2-text",
  accepted: "bg-fits-tint text-success-text",
  approved: "bg-fits-tint text-success-text",
  shipped: "bg-fits-tint text-success-text",
  fulfilled: "bg-fits-tint text-success-text",
  declined: "bg-error/14 text-error",
  cancelled: "border border-border text-text-2-text",
};

export function StatePill({ state }: { state: OrderState | SampleState }) {
  const t = useT();
  return (
    <span
      data-testid="wholesale-state"
      data-state={state}
      className={clsx(
        "inline-flex h-6 shrink-0 items-center whitespace-nowrap rounded-pill px-2 text-micro font-semibold",
        STATE_TONE[state],
      )}
    >
      {t(STATE_LABEL[state])}
    </span>
  );
}

/** What a refusal says, in words: the server's message and, for a minimum, the numbers. */
export function wholesaleErrorText(
  error: Error | null,
  currency?: string,
): string | null {
  if (!error) return null;
  const below = belowMinimumOf(error);
  if (below) {
    const parts = [error.message];
    if (below.post_id !== undefined && below.min_units !== undefined) {
      parts.push(
        tNow(
          "Minimum for this look: {units, plural, one{{units} piece} other{{units} pieces}}",
          { units: below.min_units },
        ),
      );
    }
    if (below.min_order_units !== undefined) {
      parts.push(tNow("wholesaleMinOrder", { units: below.min_order_units }));
    }
    if (below.min_order_minor && currency) {
      parts.push(
        tNow("wholesaleMinValue", {
          amount: formatMoney(below.min_order_minor, currency),
        }),
      );
    }
    return parts.join(". ");
  }
  const reason =
    error instanceof ApiError ? String(error.details?.reason ?? "") : "";
  const code = error instanceof ApiError ? error.code : "";
  if (reason === "buyer_unverified") {
    return tNow("Staff must verify your buyer account first.");
  }
  if (reason === "buyer_required") {
    return tNow("Turn on a buyer account first.");
  }
  if (code === "sample_open") {
    return tNow("You already have an open sample request for this look.");
  }
  if (code === "order_state" || code === "sample_state") {
    return tNow("This request has already moved on, so it was refreshed.");
  }
  return tNow("Couldn’t send — try again.");
}

/** A sheet that asks for one note, required or not, and confirms. */
export function NoteSheet({
  open,
  title,
  intro,
  label,
  confirmLabel,
  required,
  busy,
  onClose,
  onConfirm,
}: {
  open: boolean;
  title: string;
  intro?: string;
  label: string;
  confirmLabel: string;
  required: boolean;
  busy: boolean;
  onClose: () => void;
  onConfirm: (note: string) => Promise<boolean>;
}) {
  const t = useT();
  const [note, setNote] = useState("");
  const missing = required && note.trim() === "";
  return (
    <Sheet
      open={open}
      onOpenChange={(next) => {
        if (!next) onClose();
      }}
      title={title}
      centered
      size="narrow"
    >
      <form
        className="flex flex-col gap-4"
        onSubmit={(e) => {
          e.preventDefault();
          if (missing || busy) return;
          void onConfirm(note.trim()).then((done) => {
            if (done) onClose();
          });
        }}
      >
        {intro ? <p className="text-body text-text-2">{intro}</p> : null}
        <Input
          kind="textarea"
          aria-label={label}
          placeholder={label}
          maxLength={500}
          value={note}
          onChange={(e) => setNote(e.target.value)}
        />
        <footer className="flex gap-2">
          <Button kind="secondary" className="flex-1" onClick={onClose}>
            {t("Cancel")}
          </Button>
          <Button
            type="submit"
            className="flex-1"
            disabled={missing}
            loading={busy}
          >
            {confirmLabel}
          </Button>
        </footer>
      </form>
    </Sheet>
  );
}
