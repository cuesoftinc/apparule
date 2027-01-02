"use client";

// The one line under a total the customer pays through Paystack: the
// processing fee is theirs and a refund returns the item price only. An order
// paid before the terms change gets the fee back as well (feeRefunded, the
// server's word), so its line only says that the fee is added.
import { paystackTakes } from "@/lib/paystack-currencies";
import { useT } from "@/i18n/I18nProvider";

export function PaystackFeeNote({
  currency,
  feeRefunded = false,
}: {
  currency: string;
  feeRefunded?: boolean;
}) {
  const t = useT();
  if (!paystackTakes(currency)) return null;
  return (
    <p className="text-micro text-text-2" data-testid="paystack-fee-note">
      {feeRefunded
        ? t("Paystack's processing fee is added at checkout.")
        : t(
            "Paystack's processing fee is added at checkout and isn't refundable.",
          )}
    </p>
  );
}
