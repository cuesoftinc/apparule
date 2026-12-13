import { describe, expect, it } from "vitest";
import { parseLocation } from "./parse-location";

const countries = [
  { code: "NG", name: "Nigeria" },
  { code: "GH", name: "Ghana" },
] as never;

describe("parseLocation", () => {
  it("reads the country from the last part", () => {
    expect(parseLocation("Lagos, Nigeria", countries)).toEqual({
      city: "Lagos",
      state: "Lagos",
      country: "NG",
    });
    expect(parseLocation("Ikeja, Lagos, nigeria", countries)).toEqual({
      city: "Ikeja",
      state: "Lagos",
      country: "NG",
    });
  });

  it("is null without a known country", () => {
    expect(parseLocation("Lagos", countries)).toBeNull();
    expect(parseLocation("Lagos, Mars", countries)).toBeNull();
    expect(parseLocation("Lagos, Nigeria", null)).toBeNull();
  });
});
