import { describe, expect, it } from "vitest";
import { swatchColumns } from "./TryOnPickers";

describe("swatchColumns", () => {
  it("balances nine swatches that would leave an orphan", () => {
    expect(swatchColumns(9, 380)).toBe(5);
    expect(swatchColumns(9, 358)).toBe(5);
  });

  it("keeps one row when everything fits", () => {
    expect(swatchColumns(6, 380)).toBe(6);
  });

  it("never asks for less than one column", () => {
    expect(swatchColumns(4, 10)).toBe(1);
  });
});
