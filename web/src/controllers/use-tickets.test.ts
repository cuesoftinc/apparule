import { describe, expect, it } from "vitest";
import { event } from "@/components/live/fixtures";
import type { TicketTier } from "@/models/entities/ticketing";
import {
  checkTierForm,
  maxQuantity,
  myEventTab,
  orderTotal,
  parsePriceMinor,
  priceInput,
  tierAvailability,
} from "./use-tickets";

const tier = (patch: Partial<TicketTier> = {}): TicketTier => ({
  id: "t1",
  event_id: "e1",
  name: "General",
  price_minor: 1500,
  currency: "GBP",
  quantity: 10,
  sold: 4,
  remaining: 6,
  ...patch,
});

describe("tickets controller", () => {
  it("caps an order at six tickets or what is left", () => {
    expect(maxQuantity(tier())).toBe(6);
    expect(maxQuantity(tier({ remaining: 3 }))).toBe(3);
    expect(maxQuantity(tier({ remaining: 0 }))).toBe(0);
    expect(tierAvailability(tier({ remaining: 0 }))).toBe("sold_out");
    expect(tierAvailability(tier())).toBe("open");
  });

  it("totals an order in minor units, free included", () => {
    expect(orderTotal(tier(), 3)).toBe(4500);
    expect(orderTotal(tier({ price_minor: 0 }), 3)).toBe(0);
  });

  it("reads a typed price into minor units and back", () => {
    expect(parsePriceMinor("12.50", "GBP")).toBe(1250);
    expect(parsePriceMinor("12", "GBP")).toBe(1200);
    expect(parsePriceMinor("0", "GBP")).toBe(0);
    expect(parsePriceMinor("1,200", "GBP")).toBe(120000);
    expect(parsePriceMinor("12.505", "GBP")).toBeNull();
    expect(parsePriceMinor("abc", "GBP")).toBeNull();
    expect(parsePriceMinor("", "GBP")).toBeNull();
    expect(priceInput(1250, "GBP")).toBe("12.50");
    expect(priceInput(1200, "GBP")).toBe("12");
  });

  it("names each field the tier form gets wrong", () => {
    expect(
      checkTierForm({ name: "General", priceMinor: 0, quantity: 5 }),
    ).toEqual({});
    expect(checkTierForm({ name: " ", priceMinor: null, quantity: 0 })).toEqual(
      {
        name: "Name this tier",
        price: "Enter a price, or 0 for free",
        quantity: "Enter how many tickets",
      },
    );
  });

  it("sorts a host's events into drafts, published and past", () => {
    const now = Date.parse("2099-12-01T00:00:00Z");
    expect(myEventTab(event({ status: "draft" }), now)).toBe("drafts");
    expect(myEventTab(event(), now)).toBe("published");
    expect(myEventTab(event({ status: "cancelled" }), now)).toBe("past");
    expect(myEventTab(event({ ends_at: "2099-11-30T00:00:00Z" }), now)).toBe(
      "past",
    );
  });
});
