// The mock carrier of cross-border orders (R48): the same rules as the API's
// fake carrier (api/common/internal/shipping), so a walk in TEST_MODE meets
// the same quotes, address checks, customs lines and duties note.
import type {
  CustomsItem,
  ShipmentStatus,
  ShippingAddress,
  ShippingGarment,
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

/** The API's garment table (api/common/internal/shipping/customs.go): the HS code by fibre and the default parcel. */
export const GARMENTS: ShippingGarment[] = [
  ["dress", "Dress", "620442", "620443", "620449", 600, 40, 30, 8],
  ["gown", "Gown", "620442", "620443", "620449", 1500, 50, 40, 12],
  ["skirt", "Skirt", "620452", "620453", "620459", 450, 35, 28, 7],
  ["trousers", "Trousers", "620462", "620463", "620469", 550, 38, 30, 8],
  ["shirt", "Shirt", "620520", "620530", "620590", 350, 35, 28, 6],
  ["blouse", "Blouse", "620630", "620640", "620690", 300, 35, 28, 5],
  ["jacket", "Jacket", "620432", "620433", "620439", 900, 45, 35, 10],
  ["suit", "Suit", "620412", "620413", "620419", 1800, 55, 40, 12],
  [
    "agbada",
    "Agbada or boubou",
    "621132",
    "621133",
    "621139",
    1700,
    50,
    40,
    12,
  ],
  ["kaftan", "Kaftan", "621142", "621143", "621149", 700, 40, 32, 8],
  ["headwear", "Headwear", "650500", "650500", "650500", 250, 35, 30, 15],
  [
    "accessory",
    "Scarf or accessory",
    "621490",
    "621430",
    "621490",
    200,
    30,
    20,
    5,
  ],
].map(([type, label, c, sy, o, w, l, wd, h]) => ({
  type: type as string,
  label: label as string,
  hs_cotton: c as string,
  hs_synthetic: sy as string,
  hs_other: o as string,
  weight_g: w as number,
  length_cm: l as number,
  width_cm: wd as number,
  height_cm: h as number,
}));

const garmentOf = (type: string): ShippingGarment =>
  GARMENTS.find((g) => g.type === type) ?? GARMENTS[0]!;

export function guessGarment(caption: string): string {
  const c = caption.toLowerCase();
  for (const g of ["agbada", "kaftan", "suit", "skirt", "shirt"]) {
    if (c.includes(g)) return g;
  }
  return "dress";
}

export function defaultParcel(garment: string): ShippingParcel {
  const g = garmentOf(garment);
  return {
    garment_type: g.type,
    weight_g: g.weight_g,
    length_cm: g.length_cm,
    width_cm: g.width_cm,
    height_cm: g.height_cm,
  };
}

export function hsCode(garment: string, fabric: string): string {
  const g = garmentOf(garment);
  const [cotton, synthetic, other] = [g.hs_cotton, g.hs_synthetic, g.hs_other];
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
  insuredCents: number,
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
    // The mock carrier insures at 1.5 % of the declared value, as the API's fake does.
    insurance_cents: Math.floor((insuredCents * 15) / 1000),
    insured_cents: insuredCents,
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

/** The API's parcel bounds and customs rules, field by field. */
export function validateParcel(p: Partial<ShippingParcel>): FieldError[] {
  const out: FieldError[] = [];
  if (!GARMENTS.some((g) => g.type === p.garment_type)) {
    out.push({ field: "garment_type", message: "Pick a garment type" });
  }
  const w = p.weight_g ?? 0;
  if (!Number.isInteger(w) || w < 50 || w > 30000) {
    out.push({ field: "weight_g", message: "Between 50 g and 30 kg" });
  }
  for (const f of ["length_cm", "width_cm", "height_cm"] as const) {
    const v = p[f] ?? 0;
    if (!Number.isInteger(v) || v < 1 || v > 120) {
      out.push({ field: f, message: "Between 1 and 120 cm" });
    }
  }
  return out;
}

export function normalizeHs(code: string): string | null {
  const c = code.replace(/[.\s-]/g, "");
  return /^\d{6}(\d{2}|\d{4})?$/.test(c) ? c : null;
}

export function validateCustoms(
  items: CustomsItem[],
  maxTotalCents: number,
): {
  items: CustomsItem[];
  errors: FieldError[];
} {
  const errors: FieldError[] = [];
  if (items.length === 0 || items.length > 20) {
    return {
      items,
      errors: [
        {
          field: "customs",
          message:
            items.length === 0 ? "At least one item" : "At most 20 lines",
        },
      ],
    };
  }
  const out = items.map((it, i) => {
    const f = (name: string) => `customs[${i}].${name}`;
    const hs = normalizeHs(it.hs_code);
    if (!hs)
      errors.push({
        field: f("hs_code"),
        message: "An HS code has 6, 8 or 10 digits",
      });
    const d = it.description.trim();
    if (d.length < 3 || d.length > 200)
      errors.push({
        field: f("description"),
        message: "Describe the contents in 3 to 200 characters",
      });
    if (!Number.isInteger(it.quantity) || it.quantity < 1 || it.quantity > 99)
      errors.push({ field: f("quantity"), message: "Between 1 and 99" });
    if (
      !Number.isInteger(it.declared_cents) ||
      it.declared_cents <= 0 ||
      it.declared_cents > MAX_DECLARED_CENTS
    )
      errors.push({
        field: f("declared_cents"),
        message: "Declared value must be above zero and a realistic price",
      });
    if (!/^[A-Z]{2}$/.test(it.origin_country))
      errors.push({
        field: f("origin_country"),
        message: "Use a two letter country code",
      });
    return { ...it, hs_code: hs ?? it.hs_code, description: d };
  });
  // The total is never more than the price of the order: a parcel is not
  // declared, or insured, for more than it was bought for.
  if (errors.length === 0) {
    const total = declaredTotal(out);
    if (total === null || total > maxTotalCents) {
      errors.push({
        field: "customs",
        message: "The declared total can't be more than the price of the order",
      });
    }
  }
  return { items: out, errors };
}

/** The most one piece may be declared at, in minor units (the API's cap). */
export const MAX_DECLARED_CENTS = 100_000_000_000;

/** Declared value of every line, quantity included; null if it does not fit safely. */
export function declaredTotal(items: CustomsItem[]): number | null {
  let total = 0;
  for (const it of items) {
    const line = it.declared_cents * it.quantity;
    if (!Number.isSafeInteger(line) || line < 0) return null;
    total += line;
    if (!Number.isSafeInteger(total)) return null;
  }
  return total;
}
