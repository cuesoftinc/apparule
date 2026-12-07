import { describe, expect, it } from "vitest";
import { lookTitle } from "./look-title";

describe("lookTitle", () => {
  it("keeps a short caption whole", () => {
    expect(lookTitle("  Ankara Suit ")).toBe("Ankara Suit");
  });

  it("cuts a long caption at 24 characters with an ellipsis", () => {
    expect(lookTitle("Indigo adire gown with a corset bodice")).toBe(
      "Indigo adire gown with a…",
    );
  });
});
