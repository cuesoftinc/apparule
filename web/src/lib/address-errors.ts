// The API's per-field answer to a refused address (details.fields[]).
import type { ApiError } from "@/lib/api";
import type { DeliveryAddress } from "@/models";

export type AddressErrors = Partial<Record<keyof DeliveryAddress, string>>;

/** The API names the contact `name`; the fieldset calls it `recipient_name`. */
export function fieldErrors(error: unknown): AddressErrors {
  const out: AddressErrors = {};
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
