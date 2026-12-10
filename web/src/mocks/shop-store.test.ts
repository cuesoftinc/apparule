// @vitest-environment node
import { describe, expect, it } from "vitest";
import { mockConnectShop, mockDisconnectShop, mockShop } from "./shop-store";

describe("mock Cueprise store", () => {
  it("connects an https store, lists its items and disconnects", () => {
    expect(mockShop("ada").connected).toBe(false);
    mockConnectShop(
      "ada",
      "https://api.shop.example.com",
      "https://shop.example.com",
    );
    const shop = mockShop("ada");
    expect(shop.connected).toBe(true);
    expect(shop.items).toHaveLength(3);
    expect(shop.items[0].url).toBe("https://shop.example.com/shop/lace-top");
    mockDisconnectShop("ada");
    expect(mockShop("ada").connected).toBe(false);
  });

  it("refuses http and a store that does not answer", () => {
    expect(() => mockConnectShop("ada", "http://shop.example.com")).toThrow();
    expect(() =>
      mockConnectShop("ada", "https://nowhere.example.com"),
    ).toThrow();
  });
});
