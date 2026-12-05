// The quote sheet's amount field takes the order's currency, with its
// minor-unit exponent (C60).
import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import { QuoteSheet } from "./OrderActionSheets";

function open(currency: string, initialQuoteCents: number | null) {
  render(
    <QuoteSheet
      open
      onOpenChange={vi.fn()}
      onSubmit={vi.fn()}
      initialQuoteCents={initialQuoteCents}
      currency={currency}
    />,
  );
  return screen.getByLabelText("Quote amount") as HTMLInputElement;
}

describe("QuoteSheet currency field", () => {
  it("shows the symbol of the order's currency, not naira", () => {
    const input = open("GBP", null);
    expect(input.parentElement).toHaveTextContent("£");
    expect(input.parentElement).not.toHaveTextContent("₦");
  });

  it("pre-fills a zero-decimal currency without dividing by 100", () => {
    expect(open("JPY", 128_000).value).toBe("128000");
  });

  it("pre-fills a two-decimal currency in major units", () => {
    expect(open("NGN", 4_500_050).value).toBe("45000.5");
  });
});
