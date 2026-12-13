import { describe, expect, it } from "vitest";
import {
  cmToFtIn,
  formatHeight,
  heightCmFromText,
  heightTextFromCm,
  heightTextTouched,
  systemForLocale,
} from "./height";

describe("systemForLocale", () => {
  it("starts imperial only in imperial regions", () => {
    expect(systemForLocale("en-US")).toBe("imperial");
    expect(systemForLocale("en-LR")).toBe("imperial");
    expect(systemForLocale("en-NG")).toBe("metric");
    expect(systemForLocale("en-GB")).toBe("metric");
    expect(systemForLocale("fr")).toBe("metric");
    expect(systemForLocale(undefined)).toBe("metric");
  });
});

describe("height conversion", () => {
  it("splits centimetres into feet and inches", () => {
    expect(cmToFtIn(172.7)).toEqual({ ft: 5, inches: 8 });
    expect(cmToFtIn(182.9)).toEqual({ ft: 6, inches: 0 });
  });

  it("formats in the chosen system", () => {
    expect(formatHeight(172.7, "imperial")).toBe("5 ft 8 in");
    expect(formatHeight(172.7, "metric")).toBe("173 cm");
  });

  it("converts ft and in to canonical cm", () => {
    const text = { cm: "", ft: "5", inches: "8" };
    expect(heightCmFromText(text, "imperial")).toBe(172.7);
  });

  it("clamps the 3 ft 3 in edge into the 100 cm contract", () => {
    const text = { cm: "", ft: "3", inches: "3" };
    expect(heightCmFromText(text, "imperial")).toBe(100);
  });

  it("rejects out-of-range and malformed heights", () => {
    expect(heightCmFromText({ cm: "", ft: "8", inches: "2" }, "imperial")).toBe(
      null,
    );
    expect(
      heightCmFromText({ cm: "", ft: "5", inches: "12" }, "imperial"),
    ).toBe(null);
    expect(heightCmFromText({ cm: "99", ft: "", inches: "" }, "metric")).toBe(
      null,
    );
    expect(heightCmFromText({ cm: "231", ft: "", inches: "" }, "metric")).toBe(
      null,
    );
    expect(heightCmFromText({ cm: "", ft: "", inches: "" }, "metric")).toBe(
      null,
    );
    expect(heightCmFromText({ cm: "173", ft: "", inches: "" }, "metric")).toBe(
      173,
    );
  });

  it("round-trips a stored height into both unit boxes", () => {
    expect(heightTextFromCm(173)).toEqual({ cm: "173", ft: "5", inches: "8" });
    expect(heightTextFromCm(null)).toEqual({ cm: "", ft: "", inches: "" });
  });

  it("knows when the active boxes are touched", () => {
    expect(heightTextTouched({ cm: "", ft: "", inches: "" }, "metric")).toBe(
      false,
    );
    expect(heightTextTouched({ cm: "", ft: "5", inches: "" }, "imperial")).toBe(
      true,
    );
  });
});
