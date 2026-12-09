import { describe, expect, it } from "vitest";
import { weightKgFromText, weightText } from "./weight";

describe("weight beside the height (R38)", () => {
  it("reads kg and lb into kg to one decimal", () => {
    expect(weightKgFromText("68.25", "metric")).toBe(68.3);
    expect(weightKgFromText("150", "imperial")).toBe(68);
  });

  it("is none for blank, text and out-of-range values", () => {
    for (const text of ["", " ", "abc", "0", "-5", "24.9", "300.1"]) {
      expect(weightKgFromText(text, "metric")).toBeNull();
    }
    expect(weightKgFromText("40", "imperial")).toBeNull();
  });

  it("writes the weight in the unit in use", () => {
    expect(weightText(68, "metric")).toBe("68.0 kg");
    expect(weightText(68, "imperial")).toBe("150 lb");
  });
});
