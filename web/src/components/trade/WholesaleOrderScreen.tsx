"use client";

// One wholesale order (R122): the lines and totals, and what each side may do
// next. The buyer cancels before the designer answers; the designer accepts
// (confirming or adjusting unit prices and the lead time), declines with a
// reason, and marks an accepted order fulfilled. No payment is shown.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { useState } from "react";
import { useRouter } from "next/navigation";
import { Banner } from "@/components/ui/Banner";
import { Button } from "@/components/ui/Button";
import { Input } from "@/components/ui/Input";
import { Sheet } from "@/components/ui/Sheet";
import { RowsSkeleton } from "@/components/dashboard/settings/PaneParts";
import { GroupTitle } from "@/components/dashboard/settings/SettingsRow";
import { TextLine } from "@/components/dashboard/settings/TradeParts";
import { useWholesaleOrder } from "@/controllers/use-wholesale-orders";
import {
  formatAgoPhrase,
  formatMoney,
  inputToMinor,
  minorToInput,
} from "@/lib/format";
import { useT } from "@/i18n/I18nProvider";
import type { OrderAcceptInput, WholesaleOrder } from "@/models/entities/trade";
import {
  NoteSheet,
  StatePill,
  WHOLESALE_PATH,
  useWholesaleError,
} from "./wholesale-parts";
import { ErrorState } from "@/components/ui/ErrorState";

function AcceptSheet({
  order,
  open,
  busy,
  onClose,
  onAccept,
}: {
  order: WholesaleOrder;
  open: boolean;
  busy: boolean;
  onClose: () => void;
  onAccept: (body: OrderAcceptInput) => Promise<boolean>;
}) {
  const t = useT();
  const [prices, setPrices] = useState<Record<string, string>>(() =>
    Object.fromEntries(
      order.lines.map((l) => [
        l.id,
        minorToInput(l.unit_price_minor, order.currency),
      ]),
    ),
  );
  const [lead, setLead] = useState(
    order.lead_time_days === null ? "" : String(order.lead_time_days),
  );
  const [note, setNote] = useState("");
  const minors = order.lines.map((l) => ({
    line_id: l.id,
    unit_price_minor: inputToMinor(prices[l.id] ?? "", order.currency),
  }));
  const valid = minors.every(
    (m) => m.unit_price_minor !== null && m.unit_price_minor > 0,
  );
  return (
    <Sheet
      open={open}
      onOpenChange={(next) => {
        if (!next) onClose();
      }}
      title={t("Accept Order")}
      centered
      size="narrow"
    >
      <form
        className="flex max-h-[70vh] flex-col gap-4 overflow-y-auto"
        onSubmit={(e) => {
          e.preventDefault();
          if (!valid || busy) return;
          const days = Number(lead.trim());
          void onAccept({
            note: note.trim(),
            ...(lead.trim() !== "" && Number.isInteger(days) && days >= 0
              ? { lead_time_days: days }
              : {}),
            lines: minors.map((m) => ({
              line_id: m.line_id,
              unit_price_minor: m.unit_price_minor as number,
            })),
          }).then((done) => {
            if (done) onClose();
          });
        }}
      >
        <p className="text-body text-text-2">
          {t("Confirm each unit price, or change it before you accept.")}
        </p>
        {order.lines.map((line) => (
          <div key={line.id} className="flex items-center gap-3">
            <span className="min-w-0 flex-1 truncate text-body text-text">
              {line.caption} · {line.size_label} × {line.quantity}
            </span>
            <Input
              kind="currency"
              currency={order.currency}
              aria-label={t("Unit price for {line}", {
                line: `${line.caption} ${line.size_label}`,
              })}
              className="w-32"
              value={prices[line.id] ?? ""}
              onChange={(e) =>
                setPrices((all) => ({ ...all, [line.id]: e.target.value }))
              }
            />
          </div>
        ))}
        <TextLine
          label={t("wholesaleLeadField")}
          value={lead}
          onChange={(next) => setLead(next.replace(/\D/g, ""))}
        />
        <TextLine
          label={t("Note to the buyer")}
          value={note}
          onChange={setNote}
          maxLength={500}
          multiline
        />
        <footer className="flex gap-2">
          <Button kind="secondary" className="flex-1" onClick={onClose}>
            {t("Cancel")}
          </Button>
          <Button
            type="submit"
            className="flex-1"
            disabled={!valid}
            loading={busy}
          >
            {t("Accept Order")}
          </Button>
        </footer>
      </form>
    </Sheet>
  );
}

function Detail({
  order,
  desk,
}: {
  order: WholesaleOrder;
  desk: ReturnType<typeof useWholesaleOrder>;
}) {
  const t = useT();
  const [sheet, setSheet] = useState<"accept" | "decline" | null>(null);
  const designer = order.as === "designer";
  const failure = useWholesaleError(desk.error, order.currency);
  const other = designer ? order.store_name : order.designer.display_name;
  return (
    <div
      className="flex flex-col gap-4 px-4 pb-6 pt-2"
      data-testid="wholesale-order"
    >
      {failure ? <Banner tone="warn">{failure}</Banner> : null}
      <div className="flex items-center gap-3">
        <div className="flex min-w-0 flex-1 flex-col">
          <span className="truncate font-display text-body-lg font-bold text-text">
            {other}
          </span>
          <span className="text-caption text-text-2">
            {formatAgoPhrase(order.created_at)}
          </span>
        </div>
        <StatePill state={order.state} />
      </div>
      {order.lead_time_days !== null ? (
        <p className="text-body text-text-2">
          {t("wholesaleLead", { days: order.lead_time_days })}
        </p>
      ) : null}
      {order.note ? (
        <p className="whitespace-pre-line break-words text-body text-text">
          {t("Note: {note}", { note: order.note })}
        </p>
      ) : null}
      {order.decision_note ? (
        <p
          data-testid="order-decision-note"
          className="whitespace-pre-line break-words text-body text-text"
        >
          {t("Reply: {note}", { note: order.decision_note })}
        </p>
      ) : null}
      <section aria-label={t("Order Lines")}>
        <GroupTitle>{t("Order Lines")}</GroupTitle>
        <ul>
          {order.lines.map((line) => {
            const unit =
              line.accepted_unit_price_minor ?? line.unit_price_minor;
            return (
              <li
                key={line.id}
                data-testid="order-line"
                className="flex items-center gap-3 border-b border-border py-2"
              >
                <span className="min-w-0 flex-1 truncate text-body text-text">
                  {line.caption} · {line.size_label}
                </span>
                <span className="tnum shrink-0 text-body text-text-2">
                  {line.quantity} × {formatMoney(unit, order.currency)}
                </span>
              </li>
            );
          })}
        </ul>
        <p
          data-testid="order-total"
          className="flex justify-between pt-3 text-body font-semibold text-text"
        >
          <span>
            {t("{units, plural, one{{units} piece} other{{units} pieces}}", {
              units: order.total_units,
            })}
          </span>
          <span className="tnum">
            {formatMoney(order.total_minor, order.currency)}
          </span>
        </p>
      </section>
      <div className="flex flex-wrap gap-2">
        {!designer && order.state === "requested" ? (
          <Button
            kind="quietDanger"
            loading={desk.busy}
            onClick={() => void desk.cancel()}
          >
            {t("Cancel Order")}
          </Button>
        ) : null}
        {designer && order.state === "requested" ? (
          <>
            <Button onClick={() => setSheet("accept")}>
              {t("Accept Order")}
            </Button>
            <Button kind="secondary" onClick={() => setSheet("decline")}>
              {t("Decline Order")}
            </Button>
          </>
        ) : null}
        {designer && order.state === "accepted" ? (
          <Button loading={desk.busy} onClick={() => void desk.fulfill()}>
            {t("Mark Fulfilled")}
          </Button>
        ) : null}
      </div>
      <AcceptSheet
        key={`accept-${order.id}-${sheet === "accept"}`}
        order={order}
        open={sheet === "accept"}
        busy={desk.busy}
        onClose={() => setSheet(null)}
        onAccept={desk.accept}
      />
      <NoteSheet
        key={`decline-${order.id}-${sheet === "decline"}`}
        open={sheet === "decline"}
        title={t("Decline Order")}
        intro={t("{name} is told why.", { name: order.store_name })}
        label={t("Reason")}
        confirmLabel={t("Decline Order")}
        required
        busy={desk.busy}
        onClose={() => setSheet(null)}
        onConfirm={desk.decline}
      />
    </div>
  );
}

export function WholesaleOrderScreen({ id }: { id: string }) {
  const t = useT();
  const router = useRouter();
  const desk = useWholesaleOrder(id);
  return (
    <section
      aria-label={t("Order")}
      className="mx-auto flex min-w-0 max-w-[640px] flex-1 flex-col"
      data-testid="wholesale-order-screen"
    >
      <PageHeader
        title={t("Order")}
        back={{ onBack: () => router.push(WHOLESALE_PATH) }}
      />
      {desk.state.status === "loading" ? (
        <RowsSkeleton sections={[3]} />
      ) : desk.state.status === "denied" ? (
        <p className="px-4 pt-2 text-body text-text-2">
          {t("This order isn’t available.")}
        </p>
      ) : desk.state.status === "error" ? (
        <ErrorState
          fill
          title={t("pressLoadFailedTitle")}
          onRetry={desk.reload}
        />
      ) : (
        <Detail order={desk.state.data} desk={desk} />
      )}
    </section>
  );
}
