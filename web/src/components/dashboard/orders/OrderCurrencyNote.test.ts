import { describe, expect, it } from "vitest";
import { orderCurrencyLine } from "./OrderCurrencyNote";

const rates = { base: "NGN", perUnit: { NGN: 1, GBP: 1_650 } };

describe("orderCurrencyLine", () => {
  it("labels the estimate and states the charge currency at pay time", () => {
    const line = orderCurrencyLine({
      cents: 70_000_000,
      currency: "NGN",
      viewerCurrency: "GBP",
      rates,
      locale: "en",
      showCharge: true,
    });
    expect(line).toBe(
      "About £424 at today’s rates · You’ll be charged ₦700,000 (NGN)",
    );
  });

  it("shows no estimate in the charge currency itself or without rates", () => {
    expect(
      orderCurrencyLine({
        cents: 100,
        currency: "NGN",
        viewerCurrency: "NGN",
        rates,
        showCharge: false,
      }),
    ).toBe("");
    expect(
      orderCurrencyLine({
        cents: 100,
        currency: "NGN",
        viewerCurrency: "GBP",
        rates: null,
        showCharge: true,
      }),
    ).toBe("You’ll be charged ₦1 (NGN)");
  });
});
