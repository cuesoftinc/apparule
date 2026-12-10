// @vitest-environment node
// The organiser side of the live mock: drafts and publishing, ticket tiers
// and checkout (oversell refused), designer invites (R23, R31).
import { beforeEach, describe, expect, it } from "vitest";
import { MockApiError } from "./http";
import { LiveStore } from "./live-store";
import { getModelsStore, resetModelsStore } from "./models-store";
import { getStore, resetStore } from "./store";

const NOW = Date.parse("2026-12-06T10:00:00Z");
const DAY = 86_400_000;
let store: LiveStore;

beforeEach(() => {
  resetStore();
  resetModelsStore();
  store = new LiveStore(() => NOW);
});

const code = (fn: () => unknown) => {
  try {
    fn();
  } catch (e) {
    if (e instanceof MockApiError) return `${e.status} ${e.code}`;
    throw e;
  }
  return "ok";
};

const body = (extra = {}) => ({
  kind: "runway_show" as const,
  title: "Studio Night",
  starts_at: new Date(NOW + DAY).toISOString(),
  ends_at: new Date(NOW + DAY + 3 * 3_600_000).toISOString(),
  timezone: "Africa/Lagos",
  online: true,
  ...extra,
});

/** A published event of amara.designs with one tier of `quantity` tickets. */
function onSale(quantity: number, price = 1500) {
  const event = store.createEvent("amara.designs", body());
  store.patchEvent("amara.designs", event.id, { status: "published" });
  const tier = store.addTier("amara.designs", event.id, {
    name: "General",
    price_minor: price,
    currency: "GBP",
    quantity,
  });
  return { event, tier };
}

describe("hosting: designers and organisers aged 18 and over", () => {
  it("lets an organiser host events and go live, and refuses a shopper", () => {
    expect(code(() => store.createEvent("kiki.adeyemi", body()))).toBe(
      "403 forbidden",
    );
    getModelsStore().enableRole("kiki.adeyemi", "organiser");
    const made = store.createEvent("kiki.adeyemi", body());
    expect(made.status).toBe("draft");
    expect(made.host.username).toBe("kiki.adeyemi");
    expect(store.create("kiki.adeyemi", { title: "Hello" }).status).toBe(
      "preparing",
    );
  });

  it("refuses an organiser under 18 for events and for live", () => {
    getModelsStore().enableRole("tola.mak", "organiser");
    getStore().accountByUsername("tola.mak").age_band = "13_17";
    expect(code(() => store.createEvent("tola.mak", body()))).toBe(
      "403 forbidden",
    );
    expect(code(() => store.create("tola.mak", { title: "Hi" }))).toBe(
      "403 forbidden",
    );
  });
});

describe("events: draft, publish, cancel, delete", () => {
  it("starts a draft only its host sees, publishes it, and lists it under mine", () => {
    const made = store.createEvent("amara.designs", body());
    expect(
      store.listEvents("kiki.adeyemi", {}, null, 100).items,
    ).not.toContainEqual(expect.objectContaining({ id: made.id }));
    expect(code(() => store.event("kiki.adeyemi", made.id))).toBe(
      "404 not_found",
    );
    const mine = store.listEvents("amara.designs", { mine: true }, null, 100);
    expect(mine.items.map((e) => e.id)).toContain(made.id);
    store.patchEvent("amara.designs", made.id, { status: "published" });
    expect(store.event("kiki.adeyemi", made.id).status).toBe("published");
  });

  it("keeps drafts, published and past events under mine, and past ones off the public list", () => {
    const mine = store.listEvents("amara.designs", { mine: true }, null, 100);
    const status = (id: string) => mine.items.find((e) => e.id === id)?.status;
    expect(status("evt-amara-evening")).toBe("published");
    expect(status("evt-amara-capsule")).toBe("draft");
    expect(status("evt-amara-trunk")).toBe("published");
    const ids = store
      .listEvents("kiki.adeyemi", {}, null, 100)
      .items.map((e) => e.id);
    expect(ids).toContain("evt-amara-evening");
    expect(ids).not.toContain("evt-amara-trunk");
    expect(ids).not.toContain("evt-amara-capsule");
  });

  it("edits an event, refuses a bad edit, and moves status one way", () => {
    const made = store.createEvent("amara.designs", body());
    const edited = store.patchEvent("amara.designs", made.id, {
      title: "Studio Night Two",
    });
    expect(edited.title).toBe("Studio Night Two");
    expect(
      code(() => store.patchEvent("amara.designs", made.id, { title: " " })),
    ).toBe("422 validation_failed");
    expect(
      code(() => store.patchEvent("kola.studio", made.id, { title: "x" })),
    ).toBe("403 forbidden");
    store.patchEvent("amara.designs", made.id, { status: "published" });
    store.patchEvent("amara.designs", made.id, { status: "cancelled" });
    expect(
      code(() =>
        store.patchEvent("amara.designs", made.id, { status: "published" }),
      ),
    ).toBe("409 invalid_transition");
    expect(store.event("amara.designs", made.id).status).toBe("cancelled");
  });

  it("deletes a draft only", () => {
    const made = store.createEvent("amara.designs", body());
    store.deleteEvent("amara.designs", made.id);
    expect(code(() => store.event("amara.designs", made.id))).toBe(
      "404 not_found",
    );
    expect(
      code(() => store.deleteEvent("amara.designs", "evt-amara-evening")),
    ).toBe("409 event_not_draft");
  });
});

describe("tickets", () => {
  it("shows ticketing on the event and the tiers to everyone", () => {
    const { event, tier } = onSale(10);
    const seen = store.event("kiki.adeyemi", event.id);
    expect(seen.ticketing).toEqual({
      from_minor: 1500,
      currency: "GBP",
      sold_out: false,
      has_tiers: true,
    });
    expect(store.ticketTiers("kiki.adeyemi", event.id).items[0]).toMatchObject({
      id: tier.id,
      remaining: 10,
    });
    expect(
      store.event("kiki.adeyemi", "evt-aso-oke-open-studio").ticketing,
    ).toBeNull();
  });

  it("lets only the host edit tiers and checks the fields", () => {
    const { event } = onSale(10);
    expect(
      code(() =>
        store.addTier("kola.studio", event.id, {
          name: "x",
          price_minor: 0,
          currency: "GBP",
          quantity: 1,
        }),
      ),
    ).toBe("403 forbidden");
    for (const bad of [
      { name: " ", price_minor: 1, quantity: 1 },
      { name: "A", price_minor: -1, quantity: 1 },
      { name: "A", price_minor: 1.5, quantity: 1 },
      { name: "A", price_minor: 1, quantity: 0 },
    ]) {
      expect(
        code(() =>
          store.addTier("amara.designs", event.id, { ...bad, currency: "GBP" }),
        ),
      ).toBe("422 validation_failed");
    }
  });

  it("refuses to oversell: the last ticket goes once", () => {
    const { event, tier } = onSale(3);
    const buy = (who: string, quantity: number) =>
      store.checkout(who, event.id, { tier_id: tier.id, quantity });
    buy("kiki.adeyemi", 2);
    expect(code(() => buy("funmi.b", 2))).toBe("409 sold_out");
    expect(
      store.ticketTiers("kiki.adeyemi", event.id).items[0]?.remaining,
    ).toBe(1);
    buy("funmi.b", 1);
    expect(code(() => buy("zainab.k", 1))).toBe("409 sold_out");
    expect(store.event("kiki.adeyemi", event.id).ticketing?.sold_out).toBe(
      true,
    );
  });

  it("takes 1 to 6 tickets and replays the same Idempotency-Key once", () => {
    const { event, tier } = onSale(20);
    for (const quantity of [0, 7, 1.5]) {
      expect(
        code(() =>
          store.checkout("kiki.adeyemi", event.id, {
            tier_id: tier.id,
            quantity,
          }),
        ),
      ).toBe("422 validation_failed");
    }
    const first = store.checkout(
      "kiki.adeyemi",
      event.id,
      { tier_id: tier.id, quantity: 2 },
      "k1",
    );
    const again = store.checkout(
      "kiki.adeyemi",
      event.id,
      { tier_id: tier.id, quantity: 2 },
      "k1",
    );
    expect(again.order.id).toBe(first.order.id);
    expect(store.ticketTiers("kiki.adeyemi", event.id).items[0]?.sold).toBe(2);
  });

  it("settles a paid tier through verify-payment and issues one code per ticket", () => {
    const { event, tier } = onSale(10);
    const out = store.checkout("kiki.adeyemi", event.id, {
      tier_id: tier.id,
      quantity: 2,
    });
    expect(out.checkout).toEqual({ provider: "paystack", url: null });
    expect(out.order).toMatchObject({ status: "pending", amount_minor: 3000 });
    expect(store.myTickets("kiki.adeyemi").items).toEqual([]);
    expect(code(() => store.verifyPayment("funmi.b", out.order.id))).toBe(
      "404 not_found",
    );
    const paid = store.verifyPayment("kiki.adeyemi", out.order.id);
    expect(paid.order.status).toBe("paid");
    expect(paid.tickets).toHaveLength(2);
    expect(new Set(paid.tickets.map((t) => t.code)).size).toBe(2);
    const mine = store.myTickets("kiki.adeyemi").items;
    expect(mine).toHaveLength(2);
    expect(mine[0]?.event.title).toBe("Studio Night");
  });

  it("confirms a free tier at once", () => {
    const { event, tier } = onSale(5, 0);
    const out = store.checkout("kiki.adeyemi", event.id, {
      tier_id: tier.id,
      quantity: 1,
    });
    expect(out.order.status).toBe("paid");
    expect(out.checkout.provider).toBe("free");
    expect(store.myTickets("kiki.adeyemi").items).toHaveLength(1);
  });

  it("sells only a published event that has not ended", () => {
    const draft = store.createEvent("amara.designs", body());
    const tier = store.addTier("amara.designs", draft.id, {
      name: "A",
      price_minor: 0,
      currency: "GBP",
      quantity: 5,
    });
    expect(
      code(() =>
        store.checkout("kiki.adeyemi", draft.id, {
          tier_id: tier.id,
          quantity: 1,
        }),
      ),
    ).toBe("404 not_found");
    expect(
      code(() =>
        store.checkout("kiki.adeyemi", "evt-amara-trunk", {
          tier_id: "tier-evening-general",
          quantity: 1,
        }),
      ),
    ).toBe("409 event_ended");
  });

  it("sums the sales for the host, by tier, and removes a tier only before it sells", () => {
    const { event, tier } = onSale(10);
    const spare = store.addTier("amara.designs", event.id, {
      name: "Spare",
      price_minor: 500,
      currency: "GBP",
      quantity: 4,
    });
    const out = store.checkout("kiki.adeyemi", event.id, {
      tier_id: tier.id,
      quantity: 2,
    });
    store.verifyPayment("kiki.adeyemi", out.order.id);
    const sales = store.sales("amara.designs", event.id);
    expect(sales).toMatchObject({
      sold: 2,
      gross_minor: 3000,
      currency: "GBP",
    });
    expect(sales.by_tier.map((t) => [t.name, t.sold])).toEqual([
      ["General", 2],
      ["Spare", 0],
    ]);
    expect(code(() => store.sales("kiki.adeyemi", event.id))).toBe(
      "403 forbidden",
    );
    expect(code(() => store.removeTier("amara.designs", tier.id))).toBe(
      "409 tier_sold",
    );
    store.removeTier("amara.designs", spare.id);
    expect(
      code(() => store.updateTier("amara.designs", tier.id, { quantity: 1 })),
    ).toBe("409 tier_oversold");
    expect(
      store.updateTier("amara.designs", tier.id, { quantity: 8 }).remaining,
    ).toBe(6);
  });
});

describe("designer invites", () => {
  const invite = (to: string, message = "") =>
    store.invite("amara.designs", "evt-amara-evening", {
      username: to,
      message,
    });

  it("invites a designer, refuses a repeat, and refuses non-designers", () => {
    const sent = invite("maisonbisi", "Join us");
    expect(sent).toMatchObject({ state: "pending", message: "Join us" });
    expect(sent.invitee.username).toBe("maisonbisi");
    expect(code(() => invite("maisonbisi"))).toBe("409 already_invited");
    expect(code(() => invite("kiki.adeyemi"))).toBe("404 not_found");
    expect(code(() => invite("nobody.here"))).toBe("404 not_found");
    expect(code(() => invite("amara.designs"))).toBe("404 not_found");
    expect(code(() => invite("tunde.o", "x".repeat(301)))).toBe(
      "422 validation_failed",
    );
    expect(
      code(() =>
        store.invite("kola.studio", "evt-amara-evening", {
          username: "tunde.o",
        }),
      ),
    ).toBe("403 forbidden");
  });

  it("shows the invitee a pending invite, and accepting adds them to the line-up", () => {
    const pending = store.myInvites("tunde.o", "pending").items;
    expect(pending.map((i) => i.id)).toEqual(["inv-seed-tunde"]);
    expect(pending[0]?.event.title).toBe("Studio Evening");
    expect(store.event("tunde.o", "evt-amara-evening").my_invite).toEqual({
      id: "inv-seed-tunde",
      state: "pending",
    });
    const lineBefore = store.event("kiki.adeyemi", "evt-amara-evening").lineup;
    expect(lineBefore?.map((d) => d.username)).toEqual(["eniola.stitches"]);
    expect(
      store.respondInvite("tunde.o", "inv-seed-tunde", "accepted").state,
    ).toBe("accepted");
    expect(
      store
        .event("kiki.adeyemi", "evt-amara-evening")
        .lineup?.map((d) => d.username),
    ).toEqual(["tunde.o", "eniola.stitches"]);
    expect(store.myInvites("tunde.o", "pending").items).toEqual([]);
  });

  it("declining leaves the line-up alone; only the invitee answers, once", () => {
    expect(
      code(() =>
        store.respondInvite("kiki.adeyemi", "inv-seed-tunde", "accepted"),
      ),
    ).toBe("404 not_found");
    store.respondInvite("tunde.o", "inv-seed-tunde", "declined");
    expect(
      store
        .event("kiki.adeyemi", "evt-amara-evening")
        .lineup?.map((d) => d.username),
    ).toEqual(["eniola.stitches"]);
    expect(
      code(() => store.respondInvite("tunde.o", "inv-seed-tunde", "accepted")),
    ).toBe("409 invite_closed");
  });

  it("lets the host list and withdraw a pending invite, and invite again after a decline", () => {
    expect(
      store.eventInvites("amara.designs", "evt-amara-evening").items,
    ).toHaveLength(2);
    expect(
      code(() => store.eventInvites("kola.studio", "evt-amara-evening")),
    ).toBe("403 forbidden");
    store.withdrawInvite("amara.designs", "inv-seed-tunde");
    expect(store.myInvites("tunde.o").items).toEqual([]);
    expect(
      code(() => store.withdrawInvite("amara.designs", "inv-seed-eniola")),
    ).toBe("409 invite_closed");
    expect(invite("tunde.o").state).toBe("pending");
    expect(store.myInvites("tunde.o", "pending").items).toHaveLength(1);
  });
});
