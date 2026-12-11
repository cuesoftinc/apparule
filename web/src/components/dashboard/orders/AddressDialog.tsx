"use client";

// An address in a centred card, checked by the API per country: its field
// errors land on the fields (R48). Serves the shopper's delivery address and
// the designer's pickup address.
import { useState } from "react";
import type { DeliveryAddress, ShippingAddress } from "@/models";
import { ApiError } from "@/lib/api";
import { AddressFieldset } from "@/components/ui/AddressFieldset";
import { Button } from "@/components/ui/Button";
import { Sheet } from "@/components/ui/Sheet";
import { tNow, N_ } from "@/i18n/marker";

type Errors = Partial<Record<keyof DeliveryAddress, string>>;

/** The API names the contact `name`; the fieldset calls it `recipient_name`. */
export function fieldErrors(error: unknown): Errors {
  const out: Errors = {};
  const fields = (error as ApiError | undefined)?.details?.fields;
  if (!Array.isArray(fields)) return out;
  for (const f of fields as { field: string; message: string }[]) {
    const key = (
      f.field === "name" ? "recipient_name" : f.field
    ) as keyof DeliveryAddress;
    out[key] = f.message;
  }
  return out;
}

export function toShipping(a: Partial<DeliveryAddress>): ShippingAddress {
  return {
    name: a.recipient_name ?? "",
    phone: a.phone ?? "",
    line1: a.line1 ?? "",
    line2: a.line2,
    city: a.city ?? "",
    state: a.state ?? "",
    postal_code: a.postal_code ?? "",
    country: a.country ?? "",
    ...(a.email ? { email: a.email } : {}),
    ...(a.company ? { company: a.company } : {}),
    ...(a.tax_id ? { tax_id: a.tax_id } : {}),
  };
}

export function fromShipping(
  a?: Partial<ShippingAddress> | null,
): Partial<DeliveryAddress> {
  if (!a) return {};
  return {
    recipient_name: a.name,
    phone: a.phone,
    line1: a.line1,
    line2: a.line2,
    city: a.city,
    state: a.state,
    postal_code: a.postal_code,
    country: a.country,
    email: a.email,
    company: a.company,
    tax_id: a.tax_id,
  };
}

export function AddressDialog({
  open,
  onOpenChange,
  title,
  initial,
  recipientLabel,
  note,
  carrierDetails,
  submitLabel = N_("Save Address"),
  initialErrors,
  onSubmit,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  title: string;
  initial: Partial<DeliveryAddress>;
  recipientLabel?: string;
  note?: string;
  carrierDetails?: boolean;
  submitLabel?: string;
  initialErrors?: Errors;
  onSubmit: (address: DeliveryAddress) => Promise<void>;
}) {
  const [value, setValue] = useState(initial);
  const [errors, setErrors] = useState<Errors>(initialErrors ?? {});
  const [busy, setBusy] = useState(false);

  return (
    <Sheet open={open} onOpenChange={onOpenChange} title={title} centered>
      <form
        className="flex flex-col gap-4"
        onSubmit={(e) => {
          e.preventDefault();
          setBusy(true);
          setErrors({});
          onSubmit(value as DeliveryAddress)
            .then(() => onOpenChange(false))
            .catch((err: unknown) => setErrors(fieldErrors(err)))
            .finally(() => setBusy(false));
        }}
      >
        <AddressFieldset
          context="delivery"
          value={value}
          onChange={setValue}
          errors={errors}
          recipientLabel={recipientLabel}
          note={note}
          carrierDetails={carrierDetails}
        />
        <footer className="flex gap-2 pt-1">
          <Button
            kind="secondary"
            className="flex-1"
            onClick={() => onOpenChange(false)}
          >
            {tNow("Cancel")}
          </Button>
          <Button
            kind="primary"
            type="submit"
            className="flex-1"
            loading={busy}
          >
            {submitLabel}
          </Button>
        </footer>
      </form>
    </Sheet>
  );
}
