import { describe, expect, it } from "vitest";
import { phoneExample } from "./phone-example";

describe("phoneExample", () => {
  it("follows the picked country's calling code", () => {
    expect(phoneExample("GH")).toBe("+233 555 012 3456");
    expect(phoneExample("us")).toBe("+1 555 012 3456");
  });

  it("names no country until one is picked", () => {
    expect(phoneExample(undefined)).toBe("+00 555 012 3456");
    expect(phoneExample("ZZ")).not.toContain("234");
  });
});
