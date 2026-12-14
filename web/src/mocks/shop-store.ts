// Mock Cueprise stores: a designer connects an https address and gets a
// store of three ready-made items; an address with "nowhere" does not answer.
import { publicAsset } from "@/lib/public-asset";
import type { Shop } from "@/models/entities/shop";
import { MockApiError } from "./http";

const holder = globalThis as unknown as {
  __apparuleShops?: Map<string, { api: string; front: string }>;
};
const stores = (holder.__apparuleShops ??= new Map());

export function mockShop(username: string): Shop {
  const store = stores.get(username.toLowerCase());
  if (!store) return { connected: false, items: [] };
  return {
    connected: true,
    store: {
      name: "Ayoni Atelier",
      logo_url: "",
      storefront_url: store.front,
    },
    items: ["Lace Top", "Ankara Wrap Skirt", "Aso Oke Cap"].map((name, i) => ({
      id: `item-${i + 1}`,
      name,
      image_url: publicAsset(`/demo/outfit-w0${[0, 1, 5][i]}.jpg`),
      price: { amount_minor: 1500000 + i * 250000, currency: "NGN" },
      url: `${store.front}/shop/${name.toLowerCase().replace(/ /g, "-")}`,
    })),
  };
}

export function mockConnectShop(
  username: string,
  apiUrl: string,
  storefrontUrl?: string,
) {
  let origin: URL;
  try {
    origin = new URL(apiUrl);
  } catch {
    origin = new URL("http://invalid");
  }
  if (origin.protocol !== "https:") {
    throw new MockApiError(
      "validation_failed",
      "Use the https address of the store, like https://shop.example.com",
      422,
    );
  }
  if (origin.hostname.includes("nowhere")) {
    throw new MockApiError(
      "store_unreachable",
      "That address does not answer like a Cueprise store",
      422,
    );
  }
  stores.set(username.toLowerCase(), {
    api: origin.origin,
    front: storefrontUrl ? new URL(storefrontUrl).origin : origin.origin,
  });
}

export function mockDisconnectShop(username: string) {
  stores.delete(username.toLowerCase());
}
