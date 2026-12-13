import { describe, expect, it } from "vitest";
import { adVat, adVatRateBp, formatVatRate } from "./ads-vat";

describe("adVat (C67)", () => {
  it("adds 7.5% on top for an advertiser in Nigeria", () => {
    expect(adVat(1_250_000, "NG")).toMatchObject({
      rate_bp: 750,
      vat_minor: 93_750,
      total_minor: 1_343_750,
      label: "VAT 7.5% (advertiser in Nigeria)",
    });
  });

  it("a 32,000 budget costs 34,400", () => {
    expect(adVat(3_200_000, "NG").total_minor).toBe(3_440_000);
  });

  it("is zero-rated outside Nigeria, with the reason", () => {
    const vat = adVat(1_000_000, "GB");
    expect(vat.vat_minor).toBe(0);
    expect(vat.total_minor).toBe(1_000_000);
    expect(vat.label).toContain("zero-rated");
  });

  it("an advertiser with no country is not taxed as Nigerian", () => {
    expect(adVatRateBp(null)).toBe(0);
    expect(adVatRateBp(undefined)).toBe(0);
  });

  it("rounds half up to the minor unit", () => {
    expect(adVat(1_001, "NG").vat_minor).toBe(75);
    expect(adVat(1, "NG").vat_minor).toBe(0);
    expect(adVat(7, "NG").vat_minor).toBe(1);
  });

  it("formats the rate", () => {
    expect(formatVatRate(750)).toBe("7.5%");
    expect(formatVatRate(0)).toBe("0%");
  });
});
