import { describe, expect, it } from "vitest";
import {
  currencyForRegion,
  localeRegion,
  viewerCurrency,
} from "./viewer-currency";

describe("viewerCurrency (C72)", () => {
  it("the account's own country names it first", () => {
    expect(viewerCurrency("GB", "en-NG")).toBe("GBP");
    expect(viewerCurrency("bg", "en-US")).toBe("EUR");
  });

  it("the browser's region answers when the account names none", () => {
    expect(viewerCurrency(null, "fr-FR")).toBe("EUR");
    expect(viewerCurrency("AQ", "ja-JP")).toBe("JPY");
  });

  it("no currency is assumed when neither names one", () => {
    expect(viewerCurrency(null, "en")).toBeNull();
    expect(viewerCurrency(undefined, undefined)).toBeNull();
    expect(viewerCurrency("AQ", "not a locale")).toBeNull();
  });

  it("reads regions and locales loosely", () => {
    expect(currencyForRegion(" ng ")).toBe("NGN");
    expect(currencyForRegion("")).toBeNull();
    expect(localeRegion("en-GB")).toBe("GB");
    expect(localeRegion("en")).toBeNull();
  });
});
