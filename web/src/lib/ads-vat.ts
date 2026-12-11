import { tNow } from "@/i18n/marker";
// Ad sales carry VAT (C67): 7.5% for advertisers in Nigeria, 0% (zero-rated
// export) outside Nigeria, added on top of the budget. Rounds half up to the
// minor unit.

export const NIGERIA_VAT_BP = 750;

export interface AdVat {
  /** Basis points: 750 is 7.5%. */
  rate_bp: number;
  vat_minor: number;
  total_minor: number;
  /** The line printed on the estimate, payment and receipt. */
  label: string;
}

export function adVatRateBp(country: string | null | undefined): number {
  return country === "NG" ? NIGERIA_VAT_BP : 0;
}

export function adVat(
  budgetMinor: number,
  country: string | null | undefined,
): AdVat {
  const rate_bp = adVatRateBp(country);
  const vat_minor = Math.floor((budgetMinor * rate_bp + 5000) / 10000);
  return {
    rate_bp,
    vat_minor,
    total_minor: budgetMinor + vat_minor,
    label:
      rate_bp === 0
        ? tNow("VAT 0% (zero-rated, advertiser outside Nigeria)")
        : tNow("VAT 7.5% (advertiser in Nigeria)"),
  };
}

/** "7.5%" for a basis-point rate. */
export function formatVatRate(rateBp: number): string {
  const value = rateBp / 100;
  return `${Number.isInteger(value) ? value : value.toFixed(1)}%`;
}
