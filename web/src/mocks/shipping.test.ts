import { beforeEach, describe, expect, it } from "vitest";
import { resetStore } from "./store";
import type { MockStore } from "./store";
import {
  declaredTotal,
  defaultParcel,
  duties,
  guessGarment,
  hsCode,
  MAX_DECLARED_CENTS,
  quoteRates,
  validateAddress,
  validateCustoms,
} from "./shipping";

const lagos = {
  name: "Ife Studio",
  phone: "+234 803 111 2222",
  line1: "5 Marina",
  city: "Lagos",
  state: "Lagos",
  postal_code: "100001",
  country: "NG",
};

describe("address rules per country", () => {
  it("accepts the postcode shape of each country", () => {
    expect(
      validateAddress({ ...lagos, country: "US", postal_code: "94107" }),
    ).toEqual([]);
    expect(
      validateAddress({ ...lagos, country: "GB", postal_code: "SW1A 1AA" }),
    ).toEqual([]);
    expect(
      validateAddress({ ...lagos, country: "AE", postal_code: "" }),
    ).toEqual([]);
  });
  it("names the field that fails", () => {
    const fields = (a: object) =>
      validateAddress({ ...lagos, ...a }).map((e) => e.field);
    expect(fields({ country: "US", postal_code: "9410" })).toEqual([
      "postal_code",
    ]);
    expect(fields({ country: "NG", postal_code: "" })).toEqual(["postal_code"]);
    expect(fields({ phone: "abc", name: "", country: "XX1" })).toEqual([
      "name",
      "phone",
      "country",
    ]);
  });
});

describe("customs and duties", () => {
  it("picks the HS code from the garment and the fibre", () => {
    expect(hsCode("dress", "Ankara cotton")).toBe("620442");
    expect(hsCode("dress", "satin")).toBe("620443");
    expect(hsCode("agbada", "Aso Oke")).toBe("621139");
    expect(guessGarment("Agbada set — royal blue")).toBe("agbada");
    expect(guessGarment("Wrap thing")).toBe("dress");
  });
  it("never quotes a duty figure it does not have", () => {
    expect(duties(false, "NG", false)).toEqual({ payer: "none", note: "" });
    const intl = duties(true, "US", false);
    expect(intl.payer).toBe("buyer_at_delivery");
    expect(intl.note).toContain("not in this price");
    expect(duties(true, "US", true).payer).toBe("included");
  });
  it("prices by route, weight and currency", () => {
    const now = new Date("2026-12-09T10:00:00Z");
    const parcel = defaultParcel("dress");
    const dom = quoteRates("NG", "NG", parcel, "USD", now, 70_000)[1]!;
    const intl = quoteRates("NG", "US", parcel, "USD", now, 70_000)[1]!;
    const heavy = quoteRates(
      "NG",
      "US",
      { ...parcel, weight_g: 6000 },
      "USD",
      now,
      70_000,
    )[1]!;
    const ngn = quoteRates(
      "NG",
      "US",
      { ...parcel, weight_g: 6000 },
      "NGN",
      now,
      70_000,
    )[1]!;
    expect(dom.amount_cents).toBeLessThan(intl.amount_cents);
    expect(heavy.amount_cents).toBeGreaterThan(intl.amount_cents);
    expect(ngn.amount_cents).toBe(heavy.amount_cents * 1500);
    expect(new Date(intl.expires_at).getTime() - now.getTime()).toBe(
      24 * 3600 * 1000,
    );
  });
});

describe("an order from quote to delivered in the mock", () => {
  let store: MockStore;
  const usa = {
    recipient_name: "Kiki Adeyemi",
    phone: "+14155550100",
    line1: "1 Market St",
    city: "San Francisco",
    state: "CA",
    postal_code: "94107",
    country: "US",
  };
  beforeEach(() => {
    store = resetStore();
  });

  it("quotes, charges quote plus shipping, buys the label, and delivers from tracking", () => {
    const id = "req-apr-1033"; // quoted, kiki.adeyemi with amara.designs
    expect(() => store.quoteShipping(id, "kiki.adeyemi")).toThrow(
      expect.objectContaining({ code: "ship_from_missing" }),
    );
    store.setShipFrom("amara.designs", lagos);
    store.updateDelivery(id, "kiki.adeyemi", usa);
    const quoted = store.quoteShipping(id, "kiki.adeyemi");
    const sh = quoted.shipping!;
    expect(sh.international).toBe(true);
    expect(sh.customs[0]!.declared_cents).toBe(quoted.quote_cents);
    expect(sh.ship_from).toEqual({
      city: "Lagos",
      state: "Lagos",
      country: "NG",
    });
    expect(sh.duties_note).toContain("not in this price");

    expect(() => store.pay(id, "kiki.adeyemi")).toThrow(
      expect.objectContaining({ code: "shipping_required" }),
    );
    const rate = sh.rates[1]!;
    store.selectShipping(id, "kiki.adeyemi", rate.id);
    const paid = store.pay(id, "kiki.adeyemi");
    expect(paid.payment!.amount_cents).toBe(
      quoted.quote_cents! + rate.amount_cents + rate.insurance_cents,
    );
    expect(paid.payment!.shipping_cents).toBe(
      rate.amount_cents + rate.insurance_cents,
    );
    // Insured at the declared value (the quote here), at the carrier's price, nothing added (R57, R58).
    expect(rate.insured_cents).toBe(quoted.quote_cents);
    expect(rate.insurance_cents).toBe(
      Math.floor((quoted.quote_cents! * 15) / 1000),
    );
    expect(paid.payment!.insurance_cents).toBe(rate.insurance_cents);
    expect(paid.payment!.platform_fee_cents).toBe(
      Math.round(quoted.quote_cents! * 0.1),
    );

    store.setStatus(id, "amara.designs", "in_progress");
    const shipped = store.setStatus(id, "amara.designs", "shipped");
    expect(shipped.tracking).toMatch(/^MK/);
    expect(store.orderFor(id, "kiki.adeyemi").shipping!.label_url).toBeNull();
    expect(store.orderFor(id, "kiki.adeyemi").shipping!.invoice_url).toBeNull();
    expect(store.orderFor(id, "kiki.adeyemi").shipping!.tracking_url).toContain(
      "track.apparule.invalid",
    );
    expect(store.orderFor(id, "amara.designs").shipping!.label_url).toContain(
      "labels",
    );
    expect(store.orderFor(id, "amara.designs").shipping!.invoice_url).toContain(
      "invoice",
    );

    for (let i = 0; i < 3; i++) store.advanceTracking(id);
    expect(store.orderFor(id, "kiki.adeyemi").status).toBe("shipped");
    const done = store.advanceTracking(id);
    // The carrier's delivery starts the auto-release clock; the payment stays held until the shopper confirms.
    expect(done.status).toBe("shipped");
    expect(done.payment!.state).toBe("held");
    expect(done.shipping!.events).toHaveLength(4);
    expect(done.shipping!.status).toBe("delivered");
    const arrived = done.shipping!.events[3]!.occurred_at;
    const seen = store.orderFor(id, "kiki.adeyemi");
    expect(new Date(seen.auto_release_at!).getTime()).toBe(
      new Date(arrived).getTime() + 14 * 24 * 3600 * 1000,
    );
    const confirmed = store.confirmDelivery(id, "kiki.adeyemi");
    expect(confirmed.status).toBe("delivered");
    expect(confirmed.payment!.state).toBe("released");
  });

  it("refuses a delivery address with the wrong postcode, naming the field", () => {
    try {
      store.updateDelivery("req-apr-1033", "kiki.adeyemi", {
        ...usa,
        postal_code: "9410",
      });
      expect.unreachable();
    } catch (e) {
      expect((e as { code: string }).code).toBe("address_invalid");
      expect(
        (e as { details: { fields: { field: string }[] } }).details.fields[0]!
          .field,
      ).toBe("postal_code");
    }
  });

  it("drops the quote when the address changes", () => {
    store.setShipFrom("amara.designs", lagos);
    store.updateDelivery("req-apr-1033", "kiki.adeyemi", usa);
    store.quoteShipping("req-apr-1033", "kiki.adeyemi");
    const moved = store.updateDelivery("req-apr-1033", "kiki.adeyemi", {
      ...usa,
      postal_code: "94108",
    });
    expect(moved.shipping).toBeNull();
  });
});

describe("the designer corrects the parcel and the customs lines", () => {
  let store: MockStore;
  beforeEach(() => {
    store = resetStore();
  });
  const quoted = () => {
    store.setShipFrom("amara.designs", lagos);
    store.updateDelivery("req-apr-1033", "kiki.adeyemi", {
      recipient_name: "Kiki",
      phone: "+14155550100",
      line1: "1 Market St",
      city: "San Francisco",
      state: "CA",
      postal_code: "94107",
      country: "US",
    });
    store.quoteShipping("req-apr-1033", "kiki.adeyemi");
  };

  it("keeps a parcel inside the carrier's bounds and says which side is wrong", () => {
    quoted();
    const parcel = {
      garment_type: "dress",
      weight_g: 900,
      length_cm: 45,
      width_cm: 32,
      height_cm: 9,
    };
    expect(
      store.setShippingParcel("req-apr-1033", "amara.designs", parcel).shipping!
        .parcel,
    ).toEqual(parcel);
    try {
      store.setShippingParcel("req-apr-1033", "amara.designs", {
        ...parcel,
        weight_g: 10,
        height_cm: 500,
      });
      expect.unreachable();
    } catch (e) {
      const fields = (
        e as { details: { fields: { field: string }[] } }
      ).details.fields.map((f) => f.field);
      expect(fields).toEqual(["weight_g", "height_cm"]);
    }
  });

  it("checks the declaration line by line and keeps the HS code to digits", () => {
    quoted();
    const line = {
      description: "Cotton dress",
      hs_code: "6204.42",
      origin_country: "NG",
      quantity: 1,
      declared_cents: 3_000_000,
    };
    const saved = store.setShippingCustoms("req-apr-1033", "amara.designs", [
      line,
    ]);
    expect(saved.shipping!.customs[0]!.hs_code).toBe("620442");
    try {
      store.setShippingCustoms("req-apr-1033", "amara.designs", [
        { ...line, hs_code: "12", declared_cents: 0 },
      ]);
      expect.unreachable();
    } catch (e) {
      const fields = (
        e as { details: { fields: { field: string }[] } }
      ).details.fields.map((f) => f.field);
      expect(fields).toEqual([
        "customs[0].hs_code",
        "customs[0].declared_cents",
      ]);
    }
  });

  it("only the order's designer may edit", () => {
    quoted();
    expect(() =>
      store.setShippingParcel("req-apr-1033", "kiki.adeyemi", {
        garment_type: "dress",
        weight_g: 600,
        length_cm: 40,
        width_cm: 30,
        height_cm: 8,
      }),
    ).toThrow(expect.objectContaining({ status: 404 }));
  });
});

describe("staff reporting of label cost against shipping paid", () => {
  it("lists a parcel packed heavier than estimated, for staff only", () => {
    const store = resetStore();
    const id = "req-apr-1033";
    store.setShipFrom("amara.designs", lagos);
    store.updateDelivery(id, "kiki.adeyemi", {
      recipient_name: "Kiki",
      phone: "+14155550100",
      line1: "1 Market St",
      city: "San Francisco",
      state: "CA",
      postal_code: "94107",
      country: "US",
    });
    const q = store.quoteShipping(id, "kiki.adeyemi");
    store.selectShipping(id, "kiki.adeyemi", q.shipping!.rates[1]!.id);
    const paid = store.pay(id, "kiki.adeyemi").payment!.shipping_cents!;
    store.setShippingParcel(id, "amara.designs", {
      garment_type: "dress",
      weight_g: 1200, // twice the 600 g estimate
      length_cm: 40,
      width_cm: 30,
      height_cm: 8,
    });
    store.setStatus(id, "amara.designs", "in_progress");
    store.setStatus(id, "amara.designs", "shipped");

    const report = store.shippingVariance("mod.sarah");
    expect(report.items).toHaveLength(1);
    expect(report.items[0]!.variance_cents).toBe(paid);
    expect(report.totals["NGN"]).toBe(paid);
    expect(() => store.shippingVariance("amara.designs")).toThrow(
      expect.objectContaining({ status: 403 }),
    );
    // the shopper never sees what the label cost the platform
    expect(
      store.orderFor(id, "kiki.adeyemi").shipping!.label_cents,
    ).toBeUndefined();
  });
});

describe("the declared value is never more than the order is worth", () => {
  const line = {
    description: "Cotton dress",
    hs_code: "620442",
    origin_country: "NG",
    quantity: 1,
    declared_cents: 1000,
  };

  it("refuses a declaration above the price, absurd values and too many lines", () => {
    const fields = (items: (typeof line)[], max = 5000) =>
      validateCustoms(items, max).errors.map((e) => e.field);
    expect(fields([{ ...line, declared_cents: 5000 }])).toEqual([]);
    expect(fields([{ ...line, declared_cents: 3000, quantity: 2 }])).toEqual([
      "customs",
    ]);
    expect(
      fields(
        [{ ...line, declared_cents: MAX_DECLARED_CENTS + 1 }],
        Number.MAX_SAFE_INTEGER,
      ),
    ).toEqual(["customs[0].declared_cents"]);
    expect(
      fields(
        Array.from({ length: 21 }, () => line),
        Number.MAX_SAFE_INTEGER,
      ),
    ).toEqual(["customs"]);
    expect(fields([{ ...line, declared_cents: 1000 }], 0)).toEqual(["customs"]);
  });

  it("sums without overflowing", () => {
    expect(
      declaredTotal([{ ...line, declared_cents: 100, quantity: 3 }, line]),
    ).toBe(1300);
    expect(
      declaredTotal([
        { ...line, declared_cents: Number.MAX_SAFE_INTEGER, quantity: 99 },
      ]),
    ).toBeNull();
    expect(
      declaredTotal([
        { ...line, declared_cents: Number.MAX_SAFE_INTEGER - 5 },
        { ...line, declared_cents: 10 },
      ]),
    ).toBeNull();
  });

  it("insures at the declared value and re-quotes when the designer changes it", () => {
    const store = resetStore();
    const id = "req-apr-1033";
    store.setShipFrom("amara.designs", lagos);
    store.updateDelivery(id, "kiki.adeyemi", {
      recipient_name: "Kiki",
      phone: "+14155550100",
      line1: "1 Market St",
      city: "San Francisco",
      state: "CA",
      postal_code: "94107",
      country: "US",
    });
    const q = store.quoteShipping(id, "kiki.adeyemi");
    store.selectShipping(id, "kiki.adeyemi", q.shipping!.rates[1]!.id);
    const price = q.quote_cents!;
    expect(() =>
      store.setShippingCustoms(id, "amara.designs", [
        { ...line, declared_cents: price + 1 },
      ]),
    ).toThrow(expect.objectContaining({ code: "customs_invalid" }));
    const lowered = store.setShippingCustoms(id, "amara.designs", [
      { ...line, declared_cents: 1_000_000 },
    ]);
    expect(lowered.shipping!.rates).toEqual([]);
    expect(lowered.shipping!.selected).toBeNull();
    const again = store.quoteShipping(id, "kiki.adeyemi");
    expect(again.shipping!.rates[1]!.insured_cents).toBe(1_000_000);
    expect(again.shipping!.rates[1]!.insurance_cents).toBe(15_000);
  });
});
