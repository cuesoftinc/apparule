// REQUEST (commission order) + satellites — data-model.md §5/§6.3/§6.5 and
// docs/order-lifecycle.md §1 (the state machine below is that contract).

import type { AccountRef } from "./reel";
import type { Review } from "./review";

export type OrderStatus =
  | "requested"
  | "quoted"
  | "paid"
  | "in_progress"
  | "shipped"
  | "delivered"
  | "refunded"
  | "declined"
  | "disputed"
  | "cancelled";

export const ORDER_STATUSES: readonly OrderStatus[] = [
  "requested",
  "quoted",
  "paid",
  "in_progress",
  "shipped",
  "delivered",
  "refunded",
  "declined",
  "disputed",
  "cancelled",
] as const;

/**
 * Allowed transitions per order-lifecycle.md §1. Terminal states have no
 * outgoing edges (delivered/refunded/declined/cancelled).
 */
export const ORDER_TRANSITIONS: Readonly<
  Record<OrderStatus, readonly OrderStatus[]>
> = {
  requested: ["quoted", "declined", "cancelled"],
  quoted: ["paid", "cancelled"],
  paid: ["in_progress", "refunded", "disputed"],
  in_progress: ["shipped", "disputed"],
  shipped: ["delivered", "disputed"],
  disputed: ["delivered", "refunded"],
  delivered: [],
  refunded: [],
  declined: [],
  cancelled: [],
};

export function canTransition(from: OrderStatus, to: OrderStatus): boolean {
  return ORDER_TRANSITIONS[from].includes(to);
}

/** Frozen at submit — later edits never mutate an order (data-model §6.3). */
export interface DeliveryAddress {
  recipient_name: string;
  phone: string;
  line1: string;
  line2?: string;
  city: string;
  state: string;
  /** Checked per country before shipping can be quoted (R48). */
  postal_code?: string;
  country: string;
  /** Pickup address only: printed on the carrier's customs forms. */
  email?: string;
  company?: string;
  tax_id?: string;
}

/** Frozen copy of vault values + method + measured_at (data-model §5); an erased copy has no method or date. */
export interface MeasurementSnapshot {
  id: string;
  request_id: string;
  values: {
    method?: string;
    measured_at?: string;
    measurements: SnapshotValue[];
    /** Measures of the buyer's list the order was placed without; absent on earlier orders. */
    missing?: string[];
    /** Placed on readings known to be too far out, before they were marked, and not shipped yet: the tailor asks before cutting. */
    confirm_before_cut?: boolean;
  };
  created_at: string;
}

export interface SnapshotValue {
  name: string;
  value_cm: number;
  /** Absent on orders placed before the source was recorded. */
  source?: "pipeline" | "manual_correction";
  /** When this value was typed or read; absent on earlier orders. */
  measured_at?: string;
  /** A length typed "to the floor, barefoot", not a finished one. */
  to_floor?: boolean;
  /** A photo reading the tailor may want to confirm; absent on earlier orders. */
  less_certain?: boolean;
}

/** The value an order takes for one measure, and the newer photo reading its buyer can pick over an older typed one. */
export interface OrderMeasurement extends SnapshotValue {
  photo?: SnapshotValue;
}

/** What an order placed now takes from the vault (GET /me/order-measurements), and the measures with no value to send. */
export interface OrderMeasurements {
  measurements: OrderMeasurement[];
  missing: string[];
}

export interface OrderEvent {
  id: string;
  request_id: string;
  /** State transitions + reminders. */
  kind: string;
  actor: "customer" | "designer" | "system" | "moderator";
  created_at: string;
}

export interface ThreadMessage {
  id: string;
  request_id: string;
  author_id: string;
  /** ≤ 1000 chars, empty on a photo-only message; images only as attachments (order-lifecycle §5). */
  body: string;
  /** The first photo. */
  image_url: string | null;
  /** Every photo, in order (at most ten). */
  attachments?: { id: string; url: string }[];
  reply_to_id?: string | null;
  /** The message a reply answers, from the same thread. */
  reply_to?: {
    id: string;
    sender?: AccountRef;
    kind: "text" | "image";
    preview: string;
    deleted: boolean;
  };
  /** Support wrote it into a disputed order's thread; author_id is "support". */
  staff?: boolean;
  created_at: string;
}

/** The checkout POST /requests/{id}/pay answers with (api/common model.Checkout); `url` is the provider's hosted page when it has one. */
export interface PayCheckout {
  provider: "paystack" | "stripe";
  reference: string;
  amount_cents: number;
  currency: string;
  shipping_cents: number;
  insurance_cents: number;
  email: string;
  public_key: string;
  url?: string;
}

export interface Payment {
  id: string;
  request_id: string;
  provider: "paystack" | "stripe";
  /** charge.success lands directly in held (Paystack capture model). */
  state: "held" | "released" | "refunded";
  currency: string;
  amount_cents: number;
  /** 10% of quote (A-1, ratified). */
  platform_fee_cents: number;
  /** The part of amount_cents that paid shipping and its insurance; fee and payout leave it out. */
  shipping_cents?: number;
  /** The insurance inside shipping_cents (R58). */
  insurance_cents?: number;
  /** What a dispute settled in part gave back to the shopper. */
  refunded_cents?: number;
  /** A card dispute with the provider: open (payout frozen), won or lost; absent when none. */
  chargeback?: "open" | "won" | "lost";
}

/** A pickup or drop-off address as the carrier reads it (R48). */
export interface ShippingAddress {
  name: string;
  phone: string;
  line1: string;
  line2?: string;
  city: string;
  state: string;
  postal_code: string;
  country: string;
  email?: string;
  company?: string;
  tax_id?: string;
}

export interface ShippingParcel {
  garment_type: string;
  weight_g: number;
  length_cm: number;
  width_cm: number;
  height_cm: number;
}

/** One label whose cost differed from the shipping the shopper paid. */
export interface ShippingVariance {
  request_id: string;
  order_number: string;
  currency: string;
  paid_cents: number;
  label_cents: number;
  /** Label cost less shipping paid: positive is the platform's cost. */
  variance_cents: number;
  at: string;
}

export interface ShippingVarianceReport {
  items: ShippingVariance[];
  totals: Record<string, number>;
}

/** A garment type the API knows: the HS code of each fibre and its default parcel. */
export interface ShippingGarment {
  type: string;
  label: string;
  hs_cotton: string;
  hs_synthetic: string;
  hs_other: string;
  weight_g: number;
  length_cm: number;
  width_cm: number;
  height_cm: number;
}

/** One line of the customs declaration. */
export interface CustomsItem {
  description: string;
  hs_code: string;
  origin_country: string;
  quantity: number;
  declared_cents: number;
}

export interface ShippingRate {
  id: string;
  carrier: string;
  service: string;
  /** The carrier's rate exactly: no margin is added (R57). */
  amount_cents: number;
  /** The carrier's price to insure the parcel at insured_cents (R58). */
  insurance_cents: number;
  insured_cents: number;
  currency: string;
  eta_min_days: number;
  eta_max_days: number;
  duties_included: boolean;
  /** Rates hold for 24 hours. */
  expires_at: string;
}

export type ShipmentStatus =
  | "quoted"
  | "selected"
  | "label_created"
  | "in_transit"
  | "out_for_delivery"
  | "delivered"
  | "exception"
  | "returned";

export interface TrackingEvent {
  key: string;
  status: ShipmentStatus;
  description: string;
  location: string;
  occurred_at: string;
}

/** An order's cross-border shipping: rates, customs, label and tracking. */
export interface Shipment {
  ship_from: Partial<ShippingAddress>;
  ship_to: ShippingAddress;
  parcel: ShippingParcel;
  customs: CustomsItem[];
  international: boolean;
  currency: string;
  rates: ShippingRate[];
  selected: ShippingRate | null;
  duties_payer: "none" | "buyer_at_delivery" | "included";
  /** What the shopper reads before paying: who pays duties and taxes. */
  duties_note: string;
  carrier: string | null;
  tracking_number: string | null;
  /** The designer's label; never sent to the shopper. */
  label_url?: string | null;
  /** The commercial invoice, where the carrier returns one; the designer's only. */
  invoice_url?: string | null;
  /** The label's file type: PDF, PNG or ZPL. */
  label_format?: string | null;
  /** The carrier's public tracking page, for both sides once a label exists. */
  tracking_url?: string | null;
  contents_type?: string;
  incoterm?: string;
  /** What the label cost the platform; staff reporting only. */
  label_cents?: number;
  labelled_at?: string;
  status: ShipmentStatus;
  events: TrackingEvent[];
}

export type DeclineReason =
  | "workload"
  | "out_of_specialty"
  | "budget_too_low"
  | "timeline_too_tight"
  | "other";

export type DisputeReason =
  | "not_received"
  | "not_as_described"
  | "size_wrong"
  | "other"
  /** The shopper's one-tap refund 14 days past due_at (never picked from the form). */
  | "overdue";

export interface CommissionRequest {
  id: string;
  /** Human display number, e.g. "APR-1042". */
  order_number: string;
  post: {
    id: string;
    caption: string;
    thumb_url: string;
  };
  customer: { id: string; username: string; avatar_url: string | null };
  designer: { id: string; username: string; avatar_url: string | null };
  status: OrderStatus;
  notes: string;
  fabric?: string;
  colour?: string;
  budget_cents: number | null;
  quote_cents: number | null;
  /** ISO 4217: the post's own, else its designer's (fixed when placed). */
  currency: string;
  due_at: string | null;
  target_date: string | null;
  tracking: string | null;
  decline_reason: DeclineReason | null;
  dispute: { reason: DisputeReason; detail: string | null } | null;
  delivery: DeliveryAddress;
  snapshot: MeasurementSnapshot;
  events: OrderEvent[];
  payment: Payment | null;
  /** Set once shipping was quoted for the order (R48). */
  shipping?: Shipment | null;
  /** The part of the payment a dispute settlement gave back to the shopper. */
  refund_cents?: number;
  /** When a shipped order confirms itself and the held payment releases. */
  auto_release_at?: string | null;
  /** A paid or in-progress order 14 days past its due date: the shopper may ask for a refund. */
  refund_open?: boolean;
  /** On a quoted order: paid now, a full refund covers Paystack's fee too, given back by hand. */
  fee_refunded?: boolean;
  /** The shopper has reviewed the order; `review` is it, on the one-order read. */
  reviewed?: boolean;
  review?: Review | null;
  created_at: string;
}

/** What a shopper pays the carrier for a rate: transport and insurance. */
export const rateTotal = (
  rate: Pick<ShippingRate, "amount_cents" | "insurance_cents">,
) => rate.amount_cents + rate.insurance_cents;
