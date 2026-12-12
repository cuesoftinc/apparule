import { describe, expect, it } from "vitest";
import { countryOptions } from "@/models/entities/reference";
import { compareNames, filterOptions, searchKey } from "./search-options";

const names = [
  "U.S. Virgin Islands",
  "Uganda",
  "Ukraine",
  "United States",
  "Côte d’Ivoire",
  "Guinea-Bissau",
];

describe("compareNames", () => {
  it("orders by letters, ignoring punctuation", () => {
    const sorted = [...names].sort(compareNames("en"));
    expect(sorted.indexOf("Uganda")).toBeLessThan(
      sorted.indexOf("U.S. Virgin Islands"),
    );
    expect(sorted.indexOf("United States")).toBeLessThan(
      sorted.indexOf("U.S. Virgin Islands"),
    );
  });
});

describe("filterOptions", () => {
  const options = names.map((label) => ({ label }));
  const labels = (q: string) => filterOptions(options, q).map((o) => o.label);

  it("returns everything for an empty query", () => {
    expect(labels("  ")).toHaveLength(names.length);
  });

  it("matches without case, accents or punctuation", () => {
    expect(labels("cote d")).toEqual(["Côte d’Ivoire"]);
    expect(labels("us virgin")).toEqual(["U.S. Virgin Islands"]);
    expect(labels("guinea bissau")).toEqual(["Guinea-Bissau"]);
  });

  it("ranks names that start with the query first, then word starts", () => {
    expect(labels("un")).toEqual(["United States"]);
    expect(labels("isl")).toEqual(["U.S. Virgin Islands"]);
  });

  it("finds an option by its keyword before partial name matches", () => {
    const found = filterOptions(
      [
        { label: "Austria", keywords: "AT" },
        { label: "Atlantis" },
        { label: "Ghana", keywords: "GH" },
      ],
      "at",
    );
    expect(found.map((o) => o.label)).toEqual(["Austria", "Atlantis"]);
  });

  it("finds nothing for a text no name holds", () => {
    expect(labels("zzz")).toEqual([]);
  });
});

describe("searchKey", () => {
  it("drops accents, punctuation and extra spaces", () => {
    expect(searchKey("  St.  Barthélemy ")).toBe("st barthelemy");
  });
});

describe("countryOptions", () => {
  it("lists real countries only, in alphabetical order", () => {
    const options = countryOptions([
      { code: "VI", name: "U.S. Virgin Islands", currency: "USD" },
      { code: "UN", name: "United Nations", currency: "" },
      { code: "UG", name: "Uganda", currency: "UGX" },
      { code: "EZ", name: "Eurozone", currency: "EUR" },
    ]);
    expect(options.map((o) => o.value)).toEqual(["UG", "VI"]);
  });
});
