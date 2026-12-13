"use client";

// The buyer's order desk on a designer's wholesale collection (R122): a size
// run per look, a running summary against the minimums, Send Order, Request
// Sample for one look in one size, and the line sheet export. No payment.
import { useState } from "react";
import Link from "next/link";
import { Download } from "@/components/icons";
import { Banner } from "@/components/ui/Banner";
import { Button } from "@/components/ui/Button";
import { ButtonGroup } from "@/components/ui/ButtonGroup";
import { Chip } from "@/components/ui/Chip";
import { GridTile } from "@/components/ui/GridTile";
import { Input } from "@/components/ui/Input";
import { Sheet } from "@/components/ui/Sheet";
import { GroupTitle } from "@/components/dashboard/settings/SettingsRow";
import { TextLine } from "@/components/dashboard/settings/TradeParts";
import { useWholesaleBuying } from "@/controllers/use-wholesale-orders";
import { formatMoney } from "@/lib/format";
import { useT } from "@/i18n/I18nProvider";
import type {
  OrderLineInput,
  WholesaleCollection,
  WholesaleLook,
} from "@/models/entities/trade";
import {
  SIZE_LABELS,
  WHOLESALE_PATH,
  useWholesaleError,
} from "./wholesale-parts";

type Quantities = Record<string, Record<string, string>>;

const wholePieces = (text: string | undefined) => {
  const n = Number((text ?? "").trim());
  return Number.isInteger(n) && n > 0 ? n : 0;
};

function SampleSheet({
  look,
  buying,
  onClose,
}: {
  look: WholesaleLook | null;
  buying: ReturnType<typeof useWholesaleBuying>;
  onClose: () => void;
}) {
  const t = useT();
  const [size, setSize] = useState<string>("M");
  const [note, setNote] = useState("");
  const failure = useWholesaleError(buying.error);
  return (
    <Sheet
      open={look !== null}
      onOpenChange={(open) => {
        if (!open) onClose();
      }}
      title={t("Request Sample")}
      centered
      size="narrow"
    >
      <form
        className="flex flex-col gap-4"
        onSubmit={(e) => {
          e.preventDefault();
          if (!look || buying.busy) return;
          void buying
            .requestSample(look.post_id, size, note.trim())
            .then((sent) => {
              if (sent) onClose();
            });
        }}
      >
        <p className="text-body text-text-2">{look?.caption}</p>
        {failure ? <Banner tone="warn">{failure}</Banner> : null}
        <div
          role="group"
          aria-label={t("Size")}
          className="flex flex-wrap gap-2"
        >
          {SIZE_LABELS.map((label) => (
            <Chip
              key={label}
              kind={size === label ? "selected" : "default"}
              label={label}
              aria-pressed={size === label}
              onClick={() => setSize(label)}
            />
          ))}
        </div>
        <TextLine
          label={t("Note to the designer")}
          value={note}
          onChange={setNote}
          maxLength={500}
          multiline
        />
        <footer className="flex gap-2">
          <Button kind="secondary" className="flex-1" onClick={onClose}>
            {t("Cancel")}
          </Button>
          <Button type="submit" className="flex-1" loading={buying.busy}>
            {t("Request Sample")}
          </Button>
        </footer>
      </form>
    </Sheet>
  );
}

export function OrderBuilder({
  username,
  data,
}: {
  username: string;
  data: WholesaleCollection;
}) {
  const t = useT();
  const buying = useWholesaleBuying(username);
  const [qty, setQty] = useState<Quantities>({});
  const [note, setNote] = useState("");
  const [sent, setSent] = useState<"order" | "sample" | null>(null);
  const [sampleFor, setSampleFor] = useState<WholesaleLook | null>(null);
  const looks = data.looks.filter((look) => look.price_minor !== null);
  const orderFailure = useWholesaleError(
    buying.error,
    data.terms.currency ?? looks[0]?.currency,
  );
  if (data.prices_locked || looks.length === 0) return null;

  const currency = data.terms.currency ?? looks[0].currency;
  const lines: OrderLineInput[] = looks.flatMap((look) =>
    SIZE_LABELS.flatMap((size) => {
      const quantity = wholePieces(qty[look.post_id]?.[size]);
      return quantity > 0
        ? [{ post_id: look.post_id, size_label: size, quantity }]
        : [];
    }),
  );
  const unitsOf = (postId: string) =>
    lines
      .filter((l) => l.post_id === postId)
      .reduce((n, l) => n + l.quantity, 0);
  const units = lines.reduce((n, l) => n + l.quantity, 0);
  const value = lines.reduce((sum, line) => {
    const look = looks.find((l) => l.post_id === line.post_id);
    return sum + line.quantity * (look?.price_minor ?? 0);
  }, 0);
  const shortLooks = looks.filter(
    (look) =>
      unitsOf(look.post_id) > 0 && unitsOf(look.post_id) < look.min_units,
  );
  const shortUnits = units > 0 && units < data.terms.min_order_units;
  const shortValue =
    units > 0 &&
    data.terms.min_order_minor !== null &&
    value < data.terms.min_order_minor;
  const ready =
    units > 0 && shortLooks.length === 0 && !shortUnits && !shortValue;
  const failure = sampleFor ? null : orderFailure;

  return (
    <div className="flex flex-col pb-2" data-testid="order-builder">
      <GroupTitle>{t("Place an Order")}</GroupTitle>
      {sent === "order" ? (
        <div className="px-4 pb-2">
          <Banner tone="info">
            {t("Order sent. The designer will answer it.")}{" "}
            <Link
              href={WHOLESALE_PATH}
              className="cursor-pointer font-semibold text-link hover:underline"
            >
              {t("Orders and Samples")}
            </Link>
          </Banner>
        </div>
      ) : null}
      {sent === "sample" ? (
        <div className="px-4 pb-2">
          <Banner tone="info">{t("Sample requested.")}</Banner>
        </div>
      ) : null}
      {failure ? (
        <div className="px-4 pb-2">
          <Banner tone="warn">{failure}</Banner>
        </div>
      ) : null}
      <ul className="flex flex-col">
        {looks.map((look) => (
          <li
            key={look.post_id}
            data-testid="order-look"
            className="flex flex-col gap-2 border-b border-border px-4 py-3"
          >
            <div className="flex items-center gap-3">
              {look.image_url ? (
                <div className="w-14 shrink-0">
                  <GridTile src={look.image_url} alt={look.caption} />
                </div>
              ) : null}
              <div className="flex min-w-0 flex-1 flex-col">
                <span className="truncate text-body font-semibold text-text">
                  {look.caption}
                </span>
                <span className="text-caption text-text-2">
                  {formatMoney(look.price_minor ?? 0, look.currency)} ·{" "}
                  {t("wholesaleFromUnits", { units: look.min_units })}
                </span>
              </div>
              <Button
                kind="secondary"
                size="sm"
                onClick={() => {
                  buying.clear();
                  setSent(null);
                  setSampleFor(look);
                }}
              >
                {t("Request Sample")}
              </Button>
            </div>
            <div
              role="group"
              aria-label={t("Sizes for {look}", { look: look.caption })}
              className="grid grid-cols-3 gap-2 sm:grid-cols-6"
            >
              {SIZE_LABELS.map((size) => (
                <label
                  key={size}
                  className="flex flex-col gap-1 text-micro font-semibold text-text-2"
                >
                  {size}
                  <Input
                    kind="numeric"
                    inputMode="numeric"
                    aria-label={t("{size} pieces of {look}", {
                      size,
                      look: look.caption,
                    })}
                    placeholder="0"
                    value={qty[look.post_id]?.[size] ?? ""}
                    onChange={(e) => {
                      setSent(null);
                      setQty((all) => ({
                        ...all,
                        [look.post_id]: {
                          ...all[look.post_id],
                          [size]: e.target.value.replace(/\D/g, ""),
                        },
                      }));
                    }}
                  />
                </label>
              ))}
            </div>
          </li>
        ))}
      </ul>
      <section
        aria-label={t("Order Summary")}
        data-testid="order-summary"
        className="flex flex-col gap-1 px-4 pt-3"
      >
        <p className="text-body font-semibold text-text">
          {t("{units, plural, one{{units} piece} other{{units} pieces}}", {
            units,
          })}
          {" · "}
          {formatMoney(value, currency)}
        </p>
        {shortLooks.map((look) => (
          <p
            key={look.post_id}
            data-testid="order-short"
            className="text-caption text-error"
          >
            {look.caption}: {t("wholesaleFromUnits", { units: look.min_units })}
          </p>
        ))}
        {shortUnits ? (
          <p data-testid="order-short" className="text-caption text-error">
            {t("wholesaleMinOrder", { units: data.terms.min_order_units })}
          </p>
        ) : null}
        {shortValue && data.terms.min_order_minor !== null ? (
          <p data-testid="order-short" className="text-caption text-error">
            {t("wholesaleMinValue", {
              amount: formatMoney(data.terms.min_order_minor, currency),
            })}
          </p>
        ) : null}
      </section>
      <div className="flex flex-col gap-3 px-4 pt-3">
        <TextLine
          label={t("Note to the designer")}
          value={note}
          onChange={setNote}
          maxLength={500}
          multiline
        />
        <ButtonGroup fill>
          <Button
            disabled={!ready}
            loading={buying.busy && sampleFor === null}
            onClick={async () => {
              setSent(null);
              const order = await buying.placeOrder(note.trim(), lines);
              if (order) {
                setSent("order");
                setQty({});
                setNote("");
              }
            }}
          >
            {t("Send Order")}
          </Button>
          <Button
            kind="secondary"
            loading={buying.busy && sampleFor === null}
            onClick={() => void buying.exportLineSheet()}
          >
            <Download size={16} aria-hidden />
            {t("Export Line Sheet")}
          </Button>
        </ButtonGroup>
      </div>
      <SampleSheet
        key={sampleFor?.post_id ?? "none"}
        look={sampleFor}
        buying={{
          ...buying,
          requestSample: async (postId, size, sampleNote) => {
            const made = await buying.requestSample(postId, size, sampleNote);
            if (made) setSent("sample");
            return made;
          },
        }}
        onClose={() => setSampleFor(null)}
      />
    </div>
  );
}
