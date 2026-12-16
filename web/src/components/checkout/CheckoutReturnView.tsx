"use client";

// Where the hosted checkout (Stripe or Paystack) sends the customer back to:
// /ads/paid, /ads/cancelled, /orders/paid and /orders/cancelled. The API builds
// these addresses (api/common/internal/service), and
// app/checkout-returns.test.ts fails the build when one has no page here.
// Same anatomy as the EmptyState masters: icon, title, one line, one CTA.
import { useEffect } from "react";
import { CircleAlert, Check } from "@/components/icons/first-load";
import { ButtonLink } from "@/components/ui/Button";
import { BrandWordmark } from "@/components/ui/BrandWordmark";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { releaseCancelledCheckout } from "@/models/repositories/orders-repo";

export type CheckoutReturnKind = "ads" | "orders";
export type CheckoutReturnOutcome = "paid" | "cancelled";

const LINES = {
  ads: {
    paid: N_(
      "Your ad payment went through. It can take a minute to show on your campaign.",
    ),
    cancelled: N_(
      "You were not charged. Your ad is saved, so you can pay when you are ready.",
    ),
    cta: N_("View your ads"),
    href: "/dashboard/ads",
  },
  orders: {
    paid: N_(
      "Your order payment went through. It can take a minute to show on your order.",
    ),
    cancelled: N_(
      "You were not charged. Your order is still waiting for payment.",
    ),
    cta: N_("View your orders"),
    href: "/dashboard/orders",
  },
} as const;

export function CheckoutReturnView({
  kind,
  outcome,
}: {
  kind: CheckoutReturnKind;
  outcome: CheckoutReturnOutcome;
}) {
  const t = useT();
  const copy = LINES[kind];
  const paid = outcome === "paid";
  useEffect(() => {
    if (kind !== "orders" || outcome !== "cancelled") return;
    const reference = new URLSearchParams(window.location.search).get("ref");
    if (reference) void releaseCancelledCheckout(reference);
  }, [kind, outcome]);
  const Icon = paid ? Check : CircleAlert;
  return (
    <main
      id="main"
      tabIndex={-1}
      className="flex min-h-screen flex-col items-center justify-center gap-4 bg-bg px-6 text-center"
    >
      <BrandWordmark className="block h-7 w-auto" />
      <span
        className={
          paid
            ? "grid size-14 place-items-center rounded-pill border border-border text-success"
            : "grid size-14 place-items-center rounded-pill border border-border text-text-2"
        }
      >
        <Icon size={28} aria-hidden />
      </span>
      <h1 className="text-body-lg font-semibold text-text">
        {paid ? t("Payment received") : t("Payment cancelled")}
      </h1>
      <p className="max-w-sm text-body text-text-2">
        {paid ? t(copy.paid) : t(copy.cancelled)}
      </p>
      <ButtonLink href={copy.href}>{t(copy.cta)}</ButtonLink>
    </main>
  );
}
