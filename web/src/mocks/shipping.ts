// The mock carrier of cross-border orders (R48): the same rules as the API's
// fake carrier (api/common/internal/shipping), so a walk in TEST_MODE meets
// the same quotes, address checks, customs lines and duties note.
import type {
  CustomsItem,
  ShipmentStatus,
  ShippingAddress,
  ShippingParcel,
  ShippingRate,
  TrackingEvent,
} from "@/models";
import { MockApiError } from "./http";

const POSTCODES: Record<string, [RegExp, string]> = {
  US: [/^\d{5}(-\d{4})?$/, "94107"],
  GB: [/^[A-Za-z]{1,2}\d[A-Za-z\d]? ?\d[A-Za-z]{2}$/, "SW1A 1AA"],
  CA: [/^[A-Za-z]\d[A-Za-z][ -]?\d[A-Za-z]\d$/, "M5V 2T6"],
  NG: [/^\d{6}$/, "100001"],
  GH: [/^[A-Za-z]{2}-?\d{3,4}-?\d{4}$/, "GA-123-4567"],
  KE: [/^\d{5}$/, "00100"],
  ZA: [/^\d{4}$/, "2196"],
  DE: [/^\d{5}$/, "10115"],
  FR: [/^\d{5}$/, "75001"],
  NL: [/^\d{4} ?[A-Za-z]{2}$/, "1012 AB"],
  AU: [/^\d{4}$/, "2000"],
  IN: [/^\d{6}$/, "400001"],
};

export interface FieldError {
  field: string;
  message: string;
}

/** Required fields, a two letter country, a postcode of that country's shape and a dialable phone. */
export function validateAddress(a: Partial<ShippingAddress>): FieldError[] {
  const out: FieldError[] = [];
  for (const [field, label] of [
    ["name", "Required"],
    ["line1", "Required"],
    ["city", "Required"],
    ["state", "Required"],
  ] as const) {
    if (!a[field]?.trim()) out.push({ field, message: label });
  }
  if (!/^\+?[0-9][0-9 ()-]{5,18}[0-9]$/.test(a.phone?.trim() ?? "")) {
    out.push({
      field: "phone",
      message: "Enter a phone number with the country code",
    });
  }
  if (!/^[A-Z]{2}$/.test(a.country ?? "")) {
    out.push({ field: "country", message: "Use a two letter country code" });
    return out;
  }
  const rule = POSTCODES[a.country!];
  const code = a.postal_code?.trim() ?? "";
  if (rule) {
    if (!code) {
      out.push({
        field: "postal_code",
        message: `Required, for example ${rule[1]}`,
      });
    } else if (!rule[0].test(code)) {
      out.push({
        field: "postal_code",
        message: `Not a ${a.country} postcode, for example ${rule[1]}`,
      });
    }
  }
  return out;
}

export function addressError(
  message: string,
  fields: FieldError[],
  code = "address_invalid",
): MockApiError {
  return new MockApiError(code, message, 422, { fields });
}

const GARMENTS: Record<
  string,
  {
    codes: [string, string, string];
    parcel: Omit<ShippingParcel, "garment_type">;
  }
> = {
  dress: {
    codes: ["620442", "620443", "620449"],
    parcel: { weight_g: 600, length_cm: 40, width_cm: 30, height_cm: 8 },
  },
  agbada: {
    codes: ["621132", "621133", "621139"],
    parcel: { weight_g: 1700, length_cm: 50, width_cm: 40, height_cm: 12 },
  },
  kaftan: {
    codes: ["621142", "621143", "621149"],
    parcel: { weight_g: 700, length_cm: 40, width_cm: 32, height_cm: 8 },
  },
  suit: {
    codes: ["620412", "620413", "620419"],
    parcel: { weight_g: 1800, length_cm: 55, width_cm: 40, height_cm: 12 },
  },
  skirt: {
    codes: ["620452", "620453", "620459"],
    parcel: { weight_g: 450, length_cm: 35, width_cm: 28, height_cm: 7 },
  },
  shirt: {
    codes: ["620520", "620530", "620590"],
    parcel: { weight_g: 350, length_cm: 35, width_cm: 28, height_cm: 6 },
  },
};

export function guessGarment(caption: string): string {
  const c = caption.toLowerCase();
  for (const g of ["agbada", "kaftan", "suit", "skirt", "shirt"]) {
    if (c.includes(g)) return g;
  }
  return "dress";
}

export function defaultParcel(garment: string): ShippingParcel {
  return { garment_type: garment, ...GARMENTS[garment]!.parcel };
}

export function hsCode(garment: string, fabric: string): string {
  const [cotton, synthetic, other] = GARMENTS[garment]!.codes;
  const f = fabric.toLowerCase();
  if (/cotton|ankara|denim|poplin|kente|adire/.test(f)) return cotton;
  if (/polyester|nylon|satin|viscose|rayon|spandex|chiffon/.test(f)) {
    return synthetic;
  }
  return other;
}

export function defaultCustoms(
  caption: string,
  garment: string,
  fabric: string,
  origin: string,
  declaredCents: number,
): CustomsItem[] {
  return [
    {
      description: caption.split(" — ")[0]?.trim() || "Made to measure garment",
      hs_code: hsCode(garment, fabric),
      origin_country: origin,
      quantity: 1,
      declared_cents: declaredCents,
    },
  ];
}

/** Who pays duties, and the sentence the shopper reads: never a figure we do not have. */
export function duties(
  international: boolean,
  destination: string,
  included: boolean,
): { payer: "none" | "buyer_at_delivery" | "included"; note: string } {
  if (!international) return { payer: "none", note: "" };
  if (included) {
    return {
      payer: "included",
      note: `Import duties and taxes for ${destination} are included in this price.`,
    };
  }
  return {
    payer: "buyer_at_delivery",
    note: `Import duties and taxes are set by ${destination} customs and are not in this price. The carrier collects them from you when the parcel is delivered.`,
  };
}

const PER_USD: Record<string, number> = {
  USD: 1,
  EUR: 0.92,
  GBP: 0.79,
  NGN: 1500,
  GHS: 15,
  KES: 130,
  ZAR: 18,
};
const REGION: Record<string, string> = {
  NG: "WA",
  GH: "WA",
  SN: "WA",
  CI: "WA",
  KE: "EA",
  TZ: "EA",
  UG: "EA",
  ZA: "SA",
  ZW: "SA",
};

export function quoteRates(
  from: string,
  to: string,
  parcel: ShippingParcel,
  currency: string,
  now: Date,
): ShippingRate[] {
  let cls = "international";
  let lo = 3;
  let hi = 7;
  let base = 5200;
  if (from === to) [cls, lo, hi, base] = ["domestic", 1, 3, 800];
  else if (REGION[from] && REGION[from] === REGION[to])
    [cls, lo, hi, base] = ["regional", 3, 6, 2400];
  const vol = Math.floor(
    (parcel.length_cm * parcel.width_cm * parcel.height_cm * 1000) / 5000,
  );
  const units = Math.ceil(Math.max(parcel.weight_g, vol) / 500);
  const usd = base + units * Math.floor(base / 4);
  const mult = PER_USD[currency] ?? 1;
  const expires = new Date(now.getTime() + 24 * 3600 * 1000).toISOString();
  const rate = (service: string, factor: number, a: number, b: number) => ({
    id: `mock-${cls}-${service.toLowerCase()}`,
    carrier: "mock",
    service,
    amount_cents: Math.round(usd * factor * mult),
    currency,
    eta_min_days: a,
    eta_max_days: b,
    duties_included: false,
    expires_at: expires,
  });
  return [
    rate("Express", 1.6, Math.max(1, lo - 2), Math.max(2, hi - 3)),
    rate("Standard", 1, lo, hi),
  ];
}

/** The carrier's story of one parcel, one step per call of the mock's advance. */
export const TRACKING_STEPS: {
  status: ShipmentStatus;
  description: string;
  location: string;
}[] = [
  {
    status: "in_transit",
    description: "Picked up and on its way",
    location: "Origin hub",
  },
  {
    status: "in_transit",
    description: "Cleared customs",
    location: "Destination country",
  },
  {
    status: "out_for_delivery",
    description: "Out for delivery",
    location: "Destination city",
  },
  {
    status: "delivered",
    description: "Delivered",
    location: "Destination city",
  },
];

export function nextEvent(count: number, now: Date): TrackingEvent | null {
  const step = TRACKING_STEPS[count - 1];
  if (!step) return null;
  return {
    key: `mock-${count}`,
    status: step.status,
    description: step.description,
    location: step.location,
    occurred_at: now.toISOString(),
  };
}
