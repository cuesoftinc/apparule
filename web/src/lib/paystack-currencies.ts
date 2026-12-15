// The currencies Paystack settles: the API's PAYSTACK_CURRENCIES default
// (api/common/internal/config/config.go). Paystack's processing fee is the
// customer's, added at checkout and not refunded (owner, 15 Dec 2026).
const PAYSTACK_CURRENCIES = new Set(["NGN", "GHS", "KES", "ZAR", "XOF", "USD"]);

export function paystackTakes(currency: string): boolean {
  return PAYSTACK_CURRENCIES.has(currency.toUpperCase());
}
