// The fields the real API's order always carries (api/common/internal/model Order and Payment have no omitempty on them). The mock's
// orders and payments run through these so a field the API sends is never missing from a mock answer (compose journey, issue 430;
// guarded by contract-parity.test.ts, which reads the Go structs).
import type { CommissionRequest, Payment } from "@/models/entities/order";

export function withPaymentContract(payment: Payment): Payment {
  return {
    refunded_cents: 0,
    shipping_cents: 0,
    insurance_cents: 0,
    ...payment,
  };
}

// As the API: set on a quoted order until the terms of 25 January 2027 begin, and left out otherwise.
export const feeRefunded = (status: string): true | undefined =>
  (status === "quoted" && Date.now() < Date.UTC(2027, 0, 24, 23)) || undefined;

export function withOrderContract(order: CommissionRequest): CommissionRequest {
  return {
    ...order,
    fabric: order.fabric ?? "",
    colour: order.colour ?? "",
    refund_cents: order.refund_cents ?? 0,
    reviewed: order.reviewed ?? false,
    auto_release_at: order.auto_release_at ?? null,
    refund_open: order.refund_open ?? false,
    fee_refunded: feeRefunded(order.status),
    payment: order.payment ? withPaymentContract(order.payment) : null,
  };
}
