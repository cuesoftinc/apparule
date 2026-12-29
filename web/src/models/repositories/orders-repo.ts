// Commission requests/orders repository — api.md §5 (Requests + Payments
// groups); transitions enforced per order-lifecycle.md §1–2.
import { env } from "@/config/env";
import { ApiError, apiFetch, type Page } from "@/lib/api";
import { type Checkout, openCheckout } from "@/lib/paystack";
import type {
  CommissionRequest,
  DeclineReason,
  DeliveryAddress,
  DisputeReason,
  OrderMeasurements,
  CustomsItem,
  ShippingAddress,
  ShippingGarment,
  ShippingParcel,
  ShippingVarianceReport,
  ThreadMessage,
} from "../entities/order";
import { pollUntil } from "./upload";

/**
 * The customer came back from the hosted page without paying. Tell the API,
 * which expires a Stripe session nobody can pay any more and frees the order;
 * a session that was paid is settled instead. Quiet on failure: the hold also
 * ends on its own.
 */
export async function releaseCancelledCheckout(
  reference: string,
): Promise<void> {
  // apr_<32 hex of the request id>_<n>: the reference names its order.
  const hex = /^apr_([0-9a-f]{32})_/.exec(reference)?.[1];
  if (!hex) return;
  const id = `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`;
  try {
    await apiFetch(`/v1/requests/${id}/verify-payment`, {
      method: "POST",
      json: { reference, cancelled: true },
    });
  } catch {
    // The hold ends by itself.
  }
}

/** POST /pay on the real backend: the order (still quoted) + its checkout. */
type PayStarted = CommissionRequest & { checkout?: Checkout };

/**
 * Real backend (§6.3): open Paystack checkout, ask the backend to verify the
 * returned reference, then wait for the shared payment settlement path.
 */
async function payOnBackend(
  id: string,
  idempotencyKey: string,
): Promise<CommissionRequest> {
  const started = await apiFetch<PayStarted>(`/v1/requests/${id}/pay`, {
    method: "POST",
    headers: { "Idempotency-Key": idempotencyKey },
  });
  if (!started.checkout) return started;
  const result = await openCheckout(started.checkout);
  if (result === "cancelled") {
    throw new ApiError("payment_cancelled", "Payment was cancelled", 409);
  }
  // A temporary verifier outage must not be reported as a failed charge;
  // the signed webhook and scheduled verifier remain independent recovery paths.
  try {
    await apiFetch<{ status: string }>(`/v1/requests/${id}/verify-payment`, {
      method: "POST",
      json: { reference: started.checkout.reference },
    });
  } catch {
    // Poll the authoritative order state below; if still quoted, show pending.
  }
  const order = await pollUntil(
    () => apiFetch<CommissionRequest>(`/v1/requests/${id}`),
    (o) => o.status !== "quoted",
    { intervalMs: 2000, timeoutMs: 90_000 },
  );
  if (order.status === "quoted") {
    throw new ApiError(
      "payment_pending",
      "Payment received — confirming it can take a minute",
      202,
    );
  }
  return order;
}

export interface RequestCreate {
  /** Measures whose newer photo reading is sent instead of the typed value. */
  photo_measures?: string[];
  notes?: string;
  fabric?: string;
  colour?: string;
  budget_cents?: number;
  currency?: string;
  target_date?: string;
  /** Try On: the fabric and colour picked, when they are the designer's own (R14). */
  fabric_id?: string;
  colour_id?: string;
  delivery: DeliveryAddress;
}

/** The fabrics and colours a look is made in (GET /posts/{id}/try-on). */
export interface LookOptions {
  fabrics: string[];
  colours: string[];
  /** False when the look cannot be requested (the viewer's own, or a designer not yet taking requests). */
  takesRequests: boolean;
}

export const ordersRepo = {
  /** GET /api/v1/me/order-measurements: what an order placed now would send. */
  measurements: () => apiFetch<OrderMeasurements>("/v1/me/order-measurements"),

  /** The look's fabric and colour names; empty lists when it names none. */
  lookOptions: async (postId: string): Promise<LookOptions> => {
    const look = await apiFetch<{
      fabrics: { name: string }[];
      colours: { name: string }[];
      takes_requests?: boolean;
    }>(`/v1/posts/${postId}/try-on`);
    return {
      fabrics: look.fabrics?.map((f) => f.name) ?? [],
      colours: look.colours?.map((c) => c.name) ?? [],
      takesRequests: look.takes_requests !== false,
    };
  },

  /** POST /api/v1/posts/{id}/requests — snapshot frozen server-side. */
  create: (postId: string, input: RequestCreate, idempotencyKey: string) =>
    apiFetch<CommissionRequest>(`/v1/posts/${postId}/requests`, {
      method: "POST",
      json: input,
      headers: { "Idempotency-Key": idempotencyKey },
    }),

  /** GET /api/v1/requests?role=customer|designer */
  list: (role: "customer" | "designer", cursor?: string) =>
    apiFetch<Page<CommissionRequest>>(
      `/v1/requests?role=${role}${cursor ? `&cursor=${cursor}` : ""}`,
    ),

  /** GET /api/v1/requests/{id} — party-only; others get 404. */
  get: (id: string) => apiFetch<CommissionRequest>(`/v1/requests/${id}`),

  /**
   * POST /api/v1/requests/{id}/quote — designer (7d expiry). The quote is in
   * the request's own currency, which the API fixed when it was placed.
   */
  quote: (id: string, quoteCents: number, dueAt: string) =>
    apiFetch<CommissionRequest>(`/v1/requests/${id}/quote`, {
      method: "POST",
      json: { quote_cents: quoteCents, due_at: dueAt },
    }),

  /** POST /api/v1/requests/{id}/decline — reason required (flows/designer §2). */
  decline: (id: string, reason: DeclineReason, note?: string) =>
    apiFetch<CommissionRequest>(`/v1/requests/${id}/decline`, {
      method: "POST",
      json: { reason, note },
    }),

  /** POST /api/v1/requests/{id}/status — designer: in_progress | shipped only. */
  setStatus: (
    id: string,
    status: "in_progress" | "shipped",
    tracking?: string,
  ) =>
    apiFetch<CommissionRequest>(`/v1/requests/${id}/status`, {
      method: "POST",
      json: { status, tracking },
    }),

  /** POST /api/v1/requests/{id}/cancel — customer withdraws / rejects the
   * quote (order-lifecycle.md §1; endpoint is mock-ahead-of-contract). */
  cancel: (id: string) =>
    apiFetch<CommissionRequest>(`/v1/requests/${id}/cancel`, {
      method: "POST",
    }),

  /**
   * POST /api/v1/requests/{id}/pay — escrow hold (MI-15). TEST_MODE: the
   * mock holds at once. Real backend: checkout, backend verification, then settlement.
   */
  pay: (id: string, idempotencyKey: string) =>
    env.testMode
      ? apiFetch<CommissionRequest>(`/v1/requests/${id}/pay`, {
          method: "POST",
          headers: { "Idempotency-Key": idempotencyKey },
        })
      : payOnBackend(id, idempotencyKey),

  /** POST /api/v1/requests/{id}/shipping/quotes — live rates in the order's currency. */
  shippingQuotes: (id: string) =>
    apiFetch<CommissionRequest>(`/v1/requests/${id}/shipping/quotes`, {
      method: "POST",
    }),

  /** POST /api/v1/requests/{id}/shipping/select — pay then adds this rate. */
  selectShipping: (id: string, rateId: string) =>
    apiFetch<CommissionRequest>(`/v1/requests/${id}/shipping/select`, {
      method: "POST",
      json: { rate_id: rateId },
    }),

  /** PUT /api/v1/requests/{id}/delivery — until payment starts; drops the quote. */
  updateDelivery: (id: string, delivery: DeliveryAddress) =>
    apiFetch<CommissionRequest>(`/v1/requests/${id}/delivery`, {
      method: "PUT",
      json: delivery,
    }),

  /** GET /api/v1/staff/shipping-variance — staff reporting of label cost against shipping paid. */
  shippingVariance: () =>
    apiFetch<ShippingVarianceReport>("/v1/staff/shipping-variance"),

  /** GET /api/v1/shipping/garments — the garment types and the HS code of each fibre. */
  shippingGarments: () =>
    apiFetch<{ items: ShippingGarment[] }>("/v1/shipping/garments").then(
      (r) => r.items,
    ),

  /** PUT /api/v1/requests/{id}/shipping/parcel — designer: the parcel as weighed. */
  setShippingParcel: (id: string, parcel: ShippingParcel) =>
    apiFetch<CommissionRequest>(`/v1/requests/${id}/shipping/parcel`, {
      method: "PUT",
      json: parcel,
    }),

  /** PUT /api/v1/requests/{id}/shipping/customs — designer: HS code, contents and declared value. */
  setShippingCustoms: (id: string, items: CustomsItem[]) =>
    apiFetch<CommissionRequest>(`/v1/requests/${id}/shipping/customs`, {
      method: "PUT",
      json: { items },
    }),

  /** GET/PUT /api/v1/me/ship-from — the designer's pickup address. */
  shipFrom: () =>
    apiFetch<{ ship_from: ShippingAddress | null }>("/v1/me/ship-from"),
  setShipFrom: (address: ShippingAddress) =>
    apiFetch<{ ship_from: ShippingAddress }>("/v1/me/ship-from", {
      method: "PUT",
      json: address,
    }),

  /** POST /api/v1/requests/{id}/confirm-delivery — releases payout (−10% fee). */
  confirmDelivery: (id: string) =>
    apiFetch<CommissionRequest>(`/v1/requests/${id}/confirm-delivery`, {
      method: "POST",
    }),

  /** POST /api/v1/requests/{id}/dispute — freezes payout. */
  dispute: (id: string, reason: DisputeReason, detail?: string) =>
    apiFetch<CommissionRequest>(`/v1/requests/${id}/dispute`, {
      method: "POST",
      json: { reason, detail },
    }),

  /** GET/POST /api/v1/requests/{id}/messages (≤1000 chars, up to ten photos, optional reply). */
  messages: (id: string, cursor?: string) =>
    apiFetch<Page<ThreadMessage>>(
      `/v1/requests/${id}/messages${cursor ? `?cursor=${cursor}` : ""}`,
    ),
  sendMessage: (
    id: string,
    input: {
      body: string;
      imageUrl?: string;
      /** Up to ten uploaded photos, in order. */
      mediaIds?: string[];
      replyToId?: string;
    },
  ) =>
    apiFetch<ThreadMessage>(`/v1/requests/${id}/messages`, {
      method: "POST",
      json: {
        body: input.body,
        image_url: input.imageUrl ?? null,
        ...(input.mediaIds?.length ? { media_ids: input.mediaIds } : {}),
        ...(input.replyToId ? { reply_to_id: input.replyToId } : {}),
      },
    }),
};
