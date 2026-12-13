import { describe, expect, it } from "vitest";
import { skinColourOf } from "./use-body-skin";

describe("skinColourOf", () => {
  it("is the swatch colour of a saved tone", () => {
    expect(skinColourOf("deep")).toBe("#68462e");
    expect(skinColourOf("very_light")).toBe("#ebc5b0");
  });

  it("is null for a tone that is not known", () => {
    expect(skinColourOf(undefined)).toBeNull();
    expect(skinColourOf("purple")).toBeNull();
  });
});
