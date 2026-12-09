"use client";

// The designer's parcel and customs editors (R48): the piece as weighed and
// packed, and what the customs form says is inside, each field with its help.
// The HS code picker lists the codes the API maps for each garment and fibre.
import { useEffect, useState } from "react";
import type { CustomsItem, ShippingGarment, ShippingParcel } from "@/models";
import { ApiError } from "@/lib/api";
import { currencySymbol, inputToMinor, minorToInput } from "@/lib/format";
import { ordersRepo } from "@/models/repositories/orders-repo";
import { Button } from "@/components/ui/Button";
import { Select } from "@/components/ui/Select";
import { Sheet } from "@/components/ui/Sheet";
import {
  LineField,
  lineInputClass,
} from "@/components/dashboard/settings/PaneParts";
import { tNow } from "@/i18n/marker";

type Errors = Record<string, string>;

/** The API's `fields` list as a map: `customs[0].hs_code` stays whole. */
export function fieldMap(error: unknown): Errors {
  const out: Errors = {};
  const fields = (error as ApiError | undefined)?.details?.fields;
  if (!Array.isArray(fields)) return out;
  for (const f of fields as { field: string; message: string }[]) {
    out[f.field] = f.message;
  }
  return out;
}

/** Every HS code the API maps, each once, with the garment and fibre it is for. */
export function hsOptions(garments: ShippingGarment[]) {
  const seen = new Map<string, string>();
  for (const g of garments) {
    for (const [code, fibre] of [
      [g.hs_cotton, "cotton"],
      [g.hs_synthetic, "man-made fibre"],
      [g.hs_other, "other fibre"],
    ] as const) {
      const label = `${g.label}, ${fibre}`;
      seen.set(code, seen.has(code) ? `${seen.get(code)} · ${label}` : label);
    }
  }
  return [...seen.entries()]
    .sort(([a], [b]) => a.localeCompare(b))
    .map(([code, label]) => ({ value: code, label: `${code} · ${label}` }));
}

function useGarments(open: boolean): ShippingGarment[] {
  const [garments, setGarments] = useState<ShippingGarment[]>([]);
  useEffect(() => {
    if (!open) return;
    let live = true;
    ordersRepo.shippingGarments().then(
      (g) => live && setGarments(g),
      () => undefined,
    );
    return () => {
      live = false;
    };
  }, [open]);
  return garments;
}

const num = (text: string) => (text.trim() === "" ? NaN : Number(text));

export function ParcelDialog({
  open,
  onOpenChange,
  parcel,
  onSubmit,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  parcel: ShippingParcel;
  onSubmit: (parcel: ShippingParcel) => Promise<unknown>;
}) {
  const garments = useGarments(open);
  const [garment, setGarment] = useState(parcel.garment_type);
  const [text, setText] = useState({
    weight_g: String(parcel.weight_g),
    length_cm: String(parcel.length_cm),
    width_cm: String(parcel.width_cm),
    height_cm: String(parcel.height_cm),
  });
  const [errors, setErrors] = useState<Errors>({});
  const [busy, setBusy] = useState(false);

  const field = (
    name: keyof typeof text,
    label: string,
    helper: string,
    unit: string,
  ) => (
    <LineField label={label} helper={helper} error={errors[name]} key={name}>
      {({ id, describedBy }) => (
        <div className="flex items-baseline gap-2">
          <input
            id={id}
            aria-describedby={describedBy}
            inputMode="numeric"
            value={text[name]}
            onChange={(e) => setText({ ...text, [name]: e.target.value })}
            className={lineInputClass()}
          />
          <span className="text-caption text-text-2">{unit}</span>
        </div>
      )}
    </LineField>
  );

  return (
    <Sheet
      open={open}
      onOpenChange={onOpenChange}
      title={tNow("Parcel")}
      centered
    >
      <form
        className="flex flex-col gap-4"
        onSubmit={(e) => {
          e.preventDefault();
          setBusy(true);
          setErrors({});
          onSubmit({
            garment_type: garment,
            weight_g: num(text.weight_g),
            length_cm: num(text.length_cm),
            width_cm: num(text.width_cm),
            height_cm: num(text.height_cm),
          })
            .then(() => onOpenChange(false))
            .catch((err: unknown) => setErrors(fieldMap(err)))
            .finally(() => setBusy(false));
        }}
      >
        <p className="text-caption text-text-2">
          {tNow(
            "The carrier prices the label from this. Weigh the piece packed, then measure the box or bag.",
          )}
        </p>
        <div className="flex flex-col gap-1">
          <span className="text-caption font-semibold text-text">
            {tNow("Garment")}
          </span>
          <Select
            aria-label={tNow("Garment")}
            options={garments.map((g) => ({ value: g.type, label: g.label }))}
            value={garment}
            onValueChange={setGarment}
            error={errors.garment_type}
          />
          <p className="text-caption text-text-2">
            {tNow("Sets the estimate and the default customs code.")}
          </p>
        </div>
        {field(
          "weight_g",
          "Weight",
          "Packed, between 50 and 30 000 grams.",
          "g",
        )}
        {field(
          "length_cm",
          "Length",
          "Longest side, 1 to 120 centimetres.",
          "cm",
        )}
        {field("width_cm", "Width", "Second side, 1 to 120 centimetres.", "cm")}
        {field(
          "height_cm",
          "Height",
          "Thickness when packed, 1 to 120 centimetres.",
          "cm",
        )}
        <footer className="flex gap-2 pt-1">
          <Button
            kind="tonal"
            className="flex-1"
            onClick={() => onOpenChange(false)}
          >
            {tNow("Cancel")}
          </Button>
          <Button
            kind="gradient-primary"
            type="submit"
            className="flex-1"
            loading={busy}
          >
            {tNow("Save Parcel")}
          </Button>
        </footer>
      </form>
    </Sheet>
  );
}

interface Draft {
  description: string;
  hs_code: string;
  origin_country: string;
  quantity: string;
  declared: string;
}

export function CustomsDialog({
  open,
  onOpenChange,
  items,
  currency,
  onSubmit,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  items: CustomsItem[];
  currency: string;
  onSubmit: (items: CustomsItem[]) => Promise<unknown>;
}) {
  const garments = useGarments(open);
  const [drafts, setDrafts] = useState<Draft[]>(
    items.map((i) => ({
      description: i.description,
      hs_code: i.hs_code,
      origin_country: i.origin_country,
      quantity: String(i.quantity),
      declared: minorToInput(i.declared_cents, currency),
    })),
  );
  const [errors, setErrors] = useState<Errors>({});
  const [busy, setBusy] = useState(false);
  const patch = (i: number, p: Partial<Draft>) =>
    setDrafts(drafts.map((d, j) => (j === i ? { ...d, ...p } : d)));
  const options = hsOptions(garments);

  return (
    <Sheet
      open={open}
      onOpenChange={onOpenChange}
      title={tNow("Customs")}
      centered
    >
      <form
        className="flex flex-col gap-5"
        onSubmit={(e) => {
          e.preventDefault();
          setBusy(true);
          setErrors({});
          onSubmit(
            drafts.map((d) => ({
              description: d.description,
              hs_code: d.hs_code,
              origin_country: d.origin_country.trim().toUpperCase(),
              quantity: num(d.quantity),
              declared_cents: inputToMinor(d.declared, currency) ?? 0,
            })),
          )
            .then(() => onOpenChange(false))
            .catch((err: unknown) => setErrors(fieldMap(err)))
            .finally(() => setBusy(false));
        }}
      >
        <p className="text-caption text-text-2">
          {tNow(
            "This is printed on the customs invoice. Customs can hold a parcel whose code, contents or value do not match what is inside.",
          )}
        </p>
        {drafts.map((d, i) => {
          const key = (name: string) => `customs[${i}].${name}`;
          return (
            <fieldset
              key={i}
              className="flex flex-col gap-3"
              data-testid={`customs-item-${i}`}
            >
              <LineField
                label={tNow("Contents")}
                helper={tNow(
                  "What is inside, in plain words, for example “Ankara cotton dress”.",
                )}
                error={errors[key("description")]}
              >
                {({ id, describedBy }) => (
                  <input
                    id={id}
                    aria-describedby={describedBy}
                    value={d.description}
                    onChange={(e) => patch(i, { description: e.target.value })}
                    className={lineInputClass()}
                  />
                )}
              </LineField>
              <div className="flex flex-col gap-1">
                <span className="text-caption font-semibold text-text">
                  {tNow("Pick an HS code")}
                </span>
                <Select
                  aria-label={tNow("HS code picker")}
                  options={options}
                  value={
                    options.some((o) => o.value === d.hs_code)
                      ? d.hs_code
                      : undefined
                  }
                  onValueChange={(hs_code) => patch(i, { hs_code })}
                  placeholder={tNow("Choose by garment and fibre")}
                />
              </div>
              <LineField
                label={tNow("HS code")}
                helper="Six, eight or ten digits. The picker fills it; type another if the carrier asks for one."
                error={errors[key("hs_code")]}
              >
                {({ id, describedBy }) => (
                  <input
                    id={id}
                    aria-describedby={describedBy}
                    inputMode="numeric"
                    value={d.hs_code}
                    onChange={(e) => patch(i, { hs_code: e.target.value })}
                    className={lineInputClass()}
                  />
                )}
              </LineField>
              <LineField
                label={tNow("Quantity")}
                helper={tNow("Pieces of this kind, 1 to 99.")}
                error={errors[key("quantity")]}
              >
                {({ id, describedBy }) => (
                  <input
                    id={id}
                    aria-describedby={describedBy}
                    inputMode="numeric"
                    value={d.quantity}
                    onChange={(e) => patch(i, { quantity: e.target.value })}
                    className={lineInputClass()}
                  />
                )}
              </LineField>
              <LineField
                label={tNow("Declared value ({symbol})", {
                  symbol: currencySymbol(currency),
                })}
                helper="What the pieces are worth in total. It starts at the price you quoted and can’t be more than the price of the order; the parcel is insured at this value."
                error={errors[key("declared_cents")]}
              >
                {({ id, describedBy }) => (
                  <input
                    id={id}
                    aria-describedby={describedBy}
                    inputMode="decimal"
                    value={d.declared}
                    onChange={(e) => patch(i, { declared: e.target.value })}
                    className={lineInputClass()}
                  />
                )}
              </LineField>
              <LineField
                label={tNow("Made in")}
                helper={tNow("Two letter country code, for example NG.")}
                error={errors[key("origin_country")]}
              >
                {({ id, describedBy }) => (
                  <input
                    id={id}
                    aria-describedby={describedBy}
                    maxLength={2}
                    value={d.origin_country}
                    onChange={(e) =>
                      patch(i, { origin_country: e.target.value })
                    }
                    className={lineInputClass()}
                  />
                )}
              </LineField>
            </fieldset>
          );
        })}
        {errors.customs ? (
          <p className="text-caption text-error">{errors.customs}</p>
        ) : null}
        <footer className="flex gap-2 pt-1">
          <Button
            kind="tonal"
            className="flex-1"
            onClick={() => onOpenChange(false)}
          >
            {tNow("Cancel")}
          </Button>
          <Button
            kind="gradient-primary"
            type="submit"
            className="flex-1"
            loading={busy}
          >
            {tNow("Save Customs")}
          </Button>
        </footer>
      </form>
    </Sheet>
  );
}
