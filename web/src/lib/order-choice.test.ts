import { describe, expect, it } from "vitest";
import { choiceLine } from "./order-choice";

describe("choiceLine (R14: Try On's choice reaches the order)", () => {
  it("names the fabric and colour", () => {
    expect(
      choiceLine({
        fabric: { id: null, name: "Satin" },
        colour: { id: "rose", name: "Rose", hex: "#DB93A3" },
      }),
    ).toBe("Fabric: Satin. Colour: Rose.");
  });
  it("is empty without a choice", () => {
    expect(choiceLine(undefined)).toBe("");
    expect(choiceLine({ fabric: null, colour: null })).toBe("");
  });
});
