// TEST_MODE stand-in for GET /countries: a spread of countries and their
// currencies, by name (the real list is every country CLDR names).
import { compareNames } from "@/lib/search-options";
import type { Country } from "@/models/entities/reference";

const CODES: [string, string][] = [
  ["AE", "AED"],
  ["CA", "CAD"],
  ["CI", "XOF"],
  ["DE", "EUR"],
  ["FR", "EUR"],
  ["GB", "GBP"],
  ["GH", "GHS"],
  ["IN", "INR"],
  ["JP", "JPY"],
  ["KE", "KES"],
  ["KR", "KRW"],
  ["NG", "NGN"],
  ["SN", "XOF"],
  ["US", "USD"],
  ["ZA", "ZAR"],
];

const names = new Intl.DisplayNames(["en"], { type: "region" });

export const MOCK_COUNTRIES: Country[] = CODES.map(([code, currency]) => ({
  code,
  name: names.of(code) ?? code,
  currency,
})).sort((a, b) => compareNames("en")(a.name, b.name));
