import { describe, expect, it } from "vitest";
import {
  currencySymbol,
  formatAgo,
  formatAgoPhrase,
  formatCm,
  formatDateTimeUtc,
  formatDateUtc,
  formatMoney,
  formatTimeUtc,
  isSameUtcDay,
} from "./format";

describe("format utilities", () => {
  it("formats kobo to naira", () => {
    expect(formatMoney(4_500_000)).toBe("₦45,000");
    expect(formatMoney(6_200_000)).toBe("₦62,000");
    expect(formatMoney(-620_000)).toBe("−₦6,200");
  });

  it("writes the currency symbol, never an ISO code (C60)", () => {
    expect(formatMoney(8_500, "GBP")).toBe("£85");
    expect(formatMoney(12_000, "EUR")).toBe("€120");
    expect(formatMoney(8_500, "USD")).toBe("$85");
    expect(formatMoney(8_500, "CAD")).toBe("$85");
    expect(formatMoney(8_550, "GBP")).toBe("£85.50");
    expect(formatMoney(-8_500, "GBP")).toBe("−£85");
    expect(formatMoney(8_500, "GHS")).toBe("GH₵85");
    expect(formatMoney(8_500, "gbp")).toBe("£85");
  });

  it("disambiguates dollar currencies only when asked", () => {
    const mixed = { disambiguate: true };
    expect(formatMoney(8_500, "USD", mixed)).toBe("US$85");
    expect(formatMoney(8_500, "CAD", mixed)).toBe("CA$85");
    expect(formatMoney(8_500, "AUD", mixed)).toBe("A$85");
    expect(formatMoney(8_500, "GBP", mixed)).toBe("£85");
    expect(formatMoney(4_500_000, "NGN", mixed)).toBe("₦45,000");
    expect(formatMoney(8_500, "SGD", mixed)).toBe("$85");
  });

  it("never throws on an unknown code and never prints it", () => {
    expect(formatMoney(8_500, "not-a-code")).toBe("¤85");
  });

  it("gives the bare symbol for field prefixes", () => {
    expect(currencySymbol()).toBe("₦");
    expect(currencySymbol("GBP")).toBe("£");
    expect(currencySymbol("USD")).toBe("$");
  });

  it("defaults to inches (A-9) — always one decimal (Figma '58.0 cm' idiom)", () => {
    // Values are canonical cm in; inches are the default display out.
    expect(formatCm(42.5)).toBe("16.7 in");
    expect(formatCm(50.8)).toBe("20.0 in");
    expect(formatCm(50.8, "in")).toBe("20.0 in");
  });

  it("keeps cm available via the unit toggle (storage stays canonical cm)", () => {
    expect(formatCm(42.5, "cm")).toBe("42.5 cm");
    expect(formatCm(42, "cm")).toBe("42.0 cm");
    expect(formatCm(92, "cm")).toBe("92.0 cm");
  });

  it("formats relative ages", () => {
    const now = new Date("2026-07-18T12:00:00Z");
    expect(formatAgo("2026-07-18T11:00:00Z", now)).toBe("1h");
    expect(formatAgo("2026-07-16T12:00:00Z", now)).toBe("2d");
    expect(formatAgo("2026-07-04T12:00:00Z", now)).toBe("2w");
  });

  it("phrases relative ages for prose meta lines (system QA: no '22 May ago')", () => {
    const now = new Date("2026-07-18T12:00:00Z");
    expect(formatAgoPhrase("2026-07-18T11:59:59Z", now)).toBe("just now");
    expect(formatAgoPhrase("2026-07-16T12:00:00Z", now)).toBe("2d ago");
    expect(formatAgoPhrase("2026-07-04T12:00:00Z", now)).toBe("2w ago");
    // ≥30d switches to an absolute date — prefixed, never suffixed with "ago"
    expect(formatAgoPhrase("2026-05-22T12:00:00Z", now)).toBe("on 22 May");
    expect(formatAgoPhrase("2026-05-22T12:00:00Z", now)).not.toMatch(/ago/);
  });

  it("UTC-derived timestamp text is timezone-stable (review P2: no SSR/client drift)", () => {
    // 23:30Z sits on a different local calendar day in most timezones
    // (e.g. Lagos = +01:00 → May 23). The formatters must read the UTC
    // clock, so every host — server or browser — emits the same string.
    expect(formatTimeUtc("2026-07-14T13:58:00Z")).toBe("13:58");
    expect(formatTimeUtc("2026-05-22T23:30:00Z")).toBe("23:30");
    expect(formatDateUtc("2026-05-22T23:30:00Z")).toBe("22 May");
    expect(formatDateTimeUtc("2026-03-04T23:30:00Z")).toBe("Mar 4, 23:30");
    // Single-digit hour/minute pad ("09:05", not "9:5").
    expect(formatTimeUtc("2026-07-14T09:05:00Z")).toBe("09:05");
  });

  it("formatAgo's ≥30d fallback reads the UTC calendar day", () => {
    const now = new Date("2026-07-18T12:00:00Z");
    // Near-midnight instant: local rendering would flip this to "23 May"
    // on UTC+ hosts, splitting SSR (UTC) from the client.
    expect(formatAgo("2026-05-22T23:30:00Z", now)).toBe("22 May");
  });

  it("same-UTC-day check ignores the host timezone", () => {
    expect(isSameUtcDay("2026-05-22T23:30:00Z", "2026-05-22T00:10:00Z")).toBe(
      true,
    );
    expect(isSameUtcDay("2026-05-22T23:30:00Z", "2026-05-23T00:10:00Z")).toBe(
      false,
    );
  });
});
