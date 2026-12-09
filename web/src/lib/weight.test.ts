import { describe, expect, it } from "vitest";
import { weightKgFromText, weightRangeText, weightTextFromKg } from "./weight";

describe("weight (R38)", () => {
  it("reads kilograms and pounds into kg", () => {
    expect(weightKgFromText("68.5", "metric")).toBe(68.5);
    expect(weightKgFromText("150", "imperial")).toBe(68);
  });

  it("blank and out of range are null", () => {
    expect(weightKgFromText("", "metric")).toBeNull();
    expect(weightKgFromText("abc", "metric")).toBeNull();
    expect(weightKgFromText("24", "metric")).toBeNull();
    expect(weightKgFromText("301", "metric")).toBeNull();
  });

  it("shows a stored kg in the unit", () => {
    expect(weightTextFromKg(68, "imperial")).toBe("150");
    expect(weightTextFromKg(70, "metric")).toBe("70");
    expect(weightTextFromKg(null, "metric")).toBe("");
  });

  it("names the range in the unit", () => {
    expect(weightRangeText("metric")).toBe("25 to 300 kg");
    expect(weightRangeText("imperial")).toBe("55 to 661 lb");
  });
});
