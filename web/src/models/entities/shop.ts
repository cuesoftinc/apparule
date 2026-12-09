// A designer's connected Cueprise store and its ready-made items (R33).
export interface ShopItem {
  id: string;
  name: string;
  image_url: string;
  price?: { amount_minor: number; currency: string };
  /** The item on the store's own storefront. */
  url: string;
}

export interface Shop {
  connected: boolean;
  store?: { name: string; logo_url: string; storefront_url: string };
  items: ShopItem[];
}
