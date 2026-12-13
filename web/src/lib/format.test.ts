import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it } from "vitest";
import { CURRENCIES } from "./currencies.generated";
import {
  currenciesClash,
  currencyExponent,
  currencySymbol,
  formatAgo,
  formatAgoLong,
  formatAgoPhrase,
  formatCm,
  joinPlace,
  formatDateTimeUtc,
  formatDateUtc,
  formatStampUtc,
  formatMoney,
  formatTimeUtc,
  inputToMinor,
  isSameUtcDay,
  minorToInput,
  moneyOptionsFor,
  formatEventStart,
} from "./format";

const contract = resolve(process.cwd(), "../api/common/contract/currency");
const readContract = (name: string) =>
  JSON.parse(readFileSync(resolve(contract, name), "utf8"));

describe("shared currency contract", () => {
  it("the web table equals the canonical table", () => {
    const rows: {
      code: string;
      symbol: string;
      disambiguated: string;
      exponent: number;
    }[] = readContract("currencies.json").currencies;
    expect(rows.length).toBeGreaterThan(50);
    expect(Object.keys(CURRENCIES).sort()).toEqual(
      rows.map((r) => r.code).sort(),
    );
    for (const r of rows) {
      expect(CURRENCIES[r.code], r.code).toEqual({
        symbol: r.symbol,
        disambiguated: r.disambiguated,
        exponent: r.exponent,
      });
    }
  });

  it("formats every golden case the way Go and Flutter do", () => {
    const golden = readContract("golden.json");
    expect(golden.format.length).toBeGreaterThan(300);
    expect(golden.clash.length).toBeGreaterThan(10);
    for (const c of golden.format) {
      expect(
        formatMoney(c.minor, c.currency, { disambiguate: c.disambiguate }),
        `${c.currency}: ${c.minor}, disambiguate ${c.disambiguate}`,
      ).toBe(c.want);
    }
    for (const c of golden.clash) {
      expect(currenciesClash(c.currencies), c.currencies.join()).toBe(c.want);
    }
  });
});

describe("format utilities", () => {
  it("formats kobo to naira", () => {
    expect(formatMoney(4_500_000, "NGN")).toBe("₦45,000");
    expect(formatMoney(6_200_000, "NGN")).toBe("₦62,000");
    expect(formatMoney(-620_000, "NGN")).toBe("\u2212₦6,200");
  });

  it("writes the currency symbol, never an ISO code (C60)", () => {
    expect(formatMoney(8_500, "GBP")).toBe("£85");
    expect(formatMoney(12_000, "EUR")).toBe("€120");
    expect(formatMoney(8_500, "USD")).toBe("$85");
    expect(formatMoney(8_500, "CAD")).toBe("$85");
    expect(formatMoney(8_550, "GBP")).toBe("£85.50");
    expect(formatMoney(-8_500, "GBP")).toBe("\u2212£85");
    expect(formatMoney(8_500, "GHS")).toBe("GH₵85");
    expect(formatMoney(8_500, "gbp")).toBe("£85");
    expect(formatMoney(85_000, "KES")).toBe("Ksh\u00a0850");
  });

  it("follows the currency's minor unit (yen, won and CFA francs have none)", () => {
    expect(formatMoney(8_550, "JPY")).toBe("¥8,550");
    expect(formatMoney(128_000, "JPY")).toBe("¥128,000");
    expect(formatMoney(8_550, "XOF")).toBe("F\u202fCFA\u00a08,550");
    expect(formatMoney(950_000, "KRW")).toBe("₩950,000");
    expect(formatMoney(1_500, "KWD")).toBe("KWD\u00a01.500");
    expect(currencyExponent("JPY")).toBe(0);
    expect(currencyExponent("NGN")).toBe(2);
    expect(currencyExponent("KWD")).toBe(3);
  });

  it("disambiguates shared symbols only when asked", () => {
    const mixed = { disambiguate: true };
    expect(formatMoney(8_500, "USD", mixed)).toBe("US$85");
    expect(formatMoney(8_500, "CAD", mixed)).toBe("CA$85");
    expect(formatMoney(8_500, "AUD", mixed)).toBe("A$85");
    expect(formatMoney(8_500, "SGD", mixed)).toBe("S$85");
    expect(formatMoney(8_500, "GBP", mixed)).toBe("£85");
    expect(formatMoney(4_500_000, "NGN", mixed)).toBe("₦45,000");
    expect(formatMoney(8_500, "SGD")).toBe("$85");
  });

  it("finds the clash from the currencies on one screen", () => {
    expect(currenciesClash(["USD", "CAD"])).toBe(true);
    expect(currenciesClash(["USD", "usd", "NGN", "GBP"])).toBe(false);
    expect(currenciesClash(["JPY", "CNY"])).toBe(true);
    expect(currenciesClash([])).toBe(false);
    expect(moneyOptionsFor(["USD", "CAD"])).toEqual({ disambiguate: true });
    const items = [
      { c: "USD", m: 8_500 },
      { c: "CAD", m: 12_000 },
    ];
    const opts = moneyOptionsFor(items.map((i) => i.c));
    expect(items.map((i) => formatMoney(i.m, i.c, opts))).toEqual([
      "US$85",
      "CA$120",
    ]);
  });

  it("writes an unknown code as the code, never throws", () => {
    expect(formatMoney(8_500, "XYZ")).toBe("XYZ\u00a085");
    expect(currencySymbol("not-a-code")).toBe("NOT-A-CODE");
  });

  it("gives the bare symbol for field prefixes", () => {
    expect(currencySymbol("NGN")).toBe("₦");
    expect(currencySymbol("GBP")).toBe("£");
    expect(currencySymbol("USD")).toBe("$");
  });

  it("converts amount fields with the currency's exponent", () => {
    expect(minorToInput(4_500_050, "NGN")).toBe("45000.5");
    expect(minorToInput(128_000, "JPY")).toBe("128000");
    expect(minorToInput(null, "NGN")).toBe("");
    expect(inputToMinor("45,000", "NGN")).toBe(4_500_000);
    expect(inputToMinor("₦45,000.50", "NGN")).toBe(4_500_050);
    expect(inputToMinor("128000", "JPY")).toBe(128_000);
    expect(inputToMinor("1.5", "KWD")).toBe(1_500);
    expect(inputToMinor("", "NGN")).toBeNull();
    expect(inputToMinor("1.2.3", "NGN")).toBeNull();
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
    expect(formatAgo("2026-07-18T11:41:00Z", now)).toBe("19m");
    expect(formatAgo("2026-07-18T11:59:40Z", now)).toBe("now");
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

  it("formatStampUtc writes the UTC date with year and time", () => {
    expect(formatStampUtc("2026-12-04T14:02:00Z")).toBe("4 Dec 2026, 14:02");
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

describe("event and age phrases (Discover, post detail)", () => {
  it("formatEventStart writes the day and the hour in 12-hour time", () => {
    const d = new Date(2026, 11, 5, 19, 0);
    expect(formatEventStart(d.toISOString())).toBe("Sat 5 Dec · 7 PM");
    const half = new Date(2026, 11, 5, 19, 30);
    expect(formatEventStart(half.toISOString())).toBe("Sat 5 Dec · 7:30 PM");
  });

  it("formatAgoLong spells the unit out", () => {
    const now = new Date("2026-12-06T12:00:00Z");
    const ago = (ms: number) => new Date(now.getTime() - ms).toISOString();
    expect(formatAgoLong(ago(20_000), now)).toBe("just now");
    expect(formatAgoLong(ago(60_000), now)).toBe("1 minute ago");
    expect(formatAgoLong(ago(19 * 3_600_000), now)).toBe("19 hours ago");
    expect(formatAgoLong(ago(2 * 86_400_000), now)).toBe("2 days ago");
  });
});

describe("joinPlace", () => {
  it("drops empty parts and repeats", () => {
    expect(joinPlace(["Lagos", "lagos", null, "Nigeria"])).toBe(
      "Lagos, Nigeria",
    );
    expect(joinPlace(["Landmark Centre", "Lagos"])).toBe(
      "Landmark Centre, Lagos",
    );
  });
});
