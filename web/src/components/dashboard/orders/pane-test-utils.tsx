// Shared mocks for the Orders pane tests.
import { vi } from "vitest";
import type { CommissionRequest, OrderStatus } from "@/models";
import { ApiError } from "@/lib/api";
import { daysAgo, fixtureOrder } from "@/components/ui/fixtures";

export const push = vi.fn();
export const showToast = vi.fn();

export const EVENT_KINDS: OrderStatus[] = [
  "requested",
  "quoted",
  "paid",
  "in_progress",
  "shipped",
  "delivered",
];

/** An order in `status`, with an event for every step up to it. */
export function orderAt(
  status: OrderStatus,
  overrides: Partial<CommissionRequest> = {},
): CommissionRequest {
  const steps = EVENT_KINDS.slice(0, EVENT_KINDS.indexOf(status) + 1);
  const kinds = steps.length > 0 ? steps : [...EVENT_KINDS.slice(0, 2), status];
  return {
    ...fixtureOrder,
    id: "req-1",
    order_number: "APR-1042",
    status,
    events: kinds.map((kind, i) => ({
      id: `ev-${i}`,
      request_id: "req-1",
      kind,
      actor: "system" as const,
      created_at: daysAgo(10 - i),
    })),
    ...overrides,
  };
}

export function orderApi(order: CommissionRequest | null, extra = {}) {
  return {
    order,
    loading: false,
    error: null,
    noAccess: false,
    notFound: false,
    reload: vi.fn(),
    quote: vi.fn().mockResolvedValue(order),
    decline: vi.fn().mockResolvedValue(order),
    setStatus: vi.fn().mockResolvedValue(order),
    pay: vi.fn().mockResolvedValue(order),
    // No carrier on the test deployment: shipping steps aside.
    shippingQuotes: vi
      .fn()
      .mockRejectedValue(
        new ApiError("shipping_unavailable", "Shipping is off", 404),
      ),
    selectShipping: vi.fn().mockResolvedValue(order),
    updateDelivery: vi.fn().mockResolvedValue(order),
    cancel: vi.fn().mockResolvedValue(order),
    confirmDelivery: vi.fn().mockResolvedValue(order),
    dispute: vi.fn().mockResolvedValue(order),
    ...extra,
  };
}
