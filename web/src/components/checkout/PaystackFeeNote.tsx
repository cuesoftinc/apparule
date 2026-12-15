"use client";

// The one line under a total the customer pays through Paystack: the
// processing fee is theirs and a refund returns the item price only.
import { paystackTakes } from "@/lib/paystack-currencies";
import { useT } from "@/i18n/I18nProvider";

export function PaystackFeeNote({ currency }: { currency: string }) {
  const t = useT();
  if (!paystackTakes(currency)) return null;
  return (
    <p className="text-micro text-text-2" data-testid="paystack-fee-note">
      {t(
        "Paystack's processing fee is added at checkout and isn't refundable.",
      )}
    </p>
  );
}
