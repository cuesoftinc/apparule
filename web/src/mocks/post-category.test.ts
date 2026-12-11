// The category rules of GET /explore, as the server applies them (R120).
import { describe, expect, it } from "vitest";
import { inCategory, parseCategory } from "./post-category";

describe("inCategory", () => {
  it("women and men match the audience tag, and unisex matches both", () => {
    expect(inCategory(["women", "dress"], "women")).toBe(true);
    expect(inCategory(["women", "dress"], "men")).toBe(false);
    expect(inCategory(["men", "agbada"], "men")).toBe(true);
    expect(inCategory(["men", "agbada"], "women")).toBe(false);
    expect(inCategory(["unisex", "print"], "women")).toBe(true);
    expect(inCategory(["unisex", "print"], "men")).toBe(true);
  });

  it("an audience tag beats the older tags a poster typed", () => {
    expect(inCategory(["men", "dress"], "women")).toBe(false);
    expect(inCategory(["women", "menswear"], "men")).toBe(false);
  });

  it("a post with no audience tag falls back to the older tags", () => {
    for (const tag of ["bridal", "weddingdress", "evening", "dress"]) {
      expect(inCategory([tag], "women"), tag).toBe(true);
      expect(inCategory([tag], "men"), tag).toBe(false);
    }
    for (const tag of ["menswear", "groom", "groomsmen", "weddingmenswear"]) {
      expect(inCategory([tag], "men"), tag).toBe(true);
      expect(inCategory([tag], "women"), tag).toBe(false);
    }
    expect(inCategory(["gown", "skirt", "senator"], "women")).toBe(false);
    expect(inCategory(["gown", "skirt", "senator"], "men")).toBe(false);
  });

  it("ankara, aso_oke and lagos match their own tags", () => {
    expect(inCategory(["ankara"], "ankara")).toBe(true);
    expect(inCategory(["aso-oke"], "aso_oke")).toBe(true);
    expect(inCategory(["asooke"], "aso_oke")).toBe(true);
    expect(inCategory(["aso oke"], "aso_oke")).toBe(false);
    expect(inCategory(["lagos"], "lagos")).toBe(true);
    expect(inCategory(["lagosbride"], "lagos")).toBe(true);
    expect(inCategory(["women"], "ankara")).toBe(false);
  });
});

describe("parseCategory", () => {
  it("takes the five categories and none", () => {
    expect(parseCategory(null)).toBeUndefined();
    expect(parseCategory("")).toBeUndefined();
    for (const c of ["women", "men", "ankara", "aso_oke", "lagos"]) {
      expect(parseCategory(c)).toBe(c);
    }
  });

  it("refuses anything else with 422", () => {
    expect(() => parseCategory("kids")).toThrow(
      expect.objectContaining({ code: "validation_failed", status: 422 }),
    );
    expect(() => parseCategory("asoOke")).toThrow();
  });
});
