import { describe, expect, it } from "vitest";
import { postalExample } from "./postal-example";

describe("postalExample", () => {
  it("follows the picked country, not a fixed US ZIP", () => {
    expect(postalExample("NG")).toBe("100001");
    expect(postalExample("gb")).toBe("SW1A 1AA");
    expect(postalExample("US")).toBe("94107");
  });

  it("has none for an unknown or unset country", () => {
    expect(postalExample("ZZ")).toBeUndefined();
    expect(postalExample(undefined)).toBeUndefined();
  });
});
