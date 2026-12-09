import { beforeEach, describe, expect, it } from "vitest";
import { MockApiError } from "./http";
import { AdsStore, REVIEW_DELAY_MS } from "./ads-store";
import { getStore, resetStore } from "./store";
import type { AdCampaignInput } from "@/models/entities/ads";

let clock = Date.UTC(2026, 11, 6, 9, 0, 0);
let store: AdsStore;

beforeEach(() => {
  clock = Date.UTC(2026, 11, 6, 9, 0, 0);
  store = new AdsStore(() => clock);
});

const DAY = 86_400_000;
const input = (over: Partial<AdCampaignInput> = {}): AdCampaignInput => ({
  name: "Ankara wrap dress",
  creative: {
    kind: "promoted_post",
    post_id: "p1",
    headline: "Ankara wrap dress, made to measure",
    cta: "view_look",
  },
  placements: ["feed"],
  audience: { kind: "interests", style_tags: ["Ankara"] },
  currency: "NGN",
  budget_minor: 1_250_000,
  starts_at: new Date(clock + 4 * DAY).toISOString(),
  ends_at: new Date(clock + 11 * DAY).toISOString(),
  ...over,
});

function code(fn: () => unknown): string {
  try {
    fn();
  } catch (e) {
    if (e instanceof MockApiError) return e.code;
    throw e;
  }
  return "none";
}

describe("ads mock store", () => {
  it("only a designer account reaches ads; a customer is refused", () => {
    expect(code(() => store.campaigns("kiki.adeyemi", null, null, 10))).toBe(
      "forbidden",
    );
    expect(store.campaigns("tunde.o", null, null, 10).items).toEqual([]);
    expect(
      store.campaigns("amara.designs", null, null, 10).items.length,
    ).toBeGreaterThanOrEqual(4);
  });

  it("filters by status and pages with a cursor", () => {
    const first = store.campaigns("amara.designs", null, null, 2);
    expect(first.items).toHaveLength(2);
    expect(first.next_cursor).toBe("2");
    const active = store.campaigns("amara.designs", "active", null, 10);
    expect(active.items.every((c) => c.status === "active")).toBe(true);
  });

  it("estimates 5,000 impressions for the minimum and refuses less", () => {
    const e = store.estimate("amara.designs", {
      placements: ["feed"],
      audience: { kind: "interests", style_tags: ["Ankara"] },
      budget_minor: 1_250_000,
      currency: "NGN",
      starts_at: "",
      ends_at: "",
    });
    expect(Math.round((e.impressions.low + e.impressions.high) / 2)).toBe(5000);
    expect(e.audience_size).toBe(18_400);
    expect(
      code(() =>
        store.estimate("amara.designs", {
          placements: ["feed"],
          audience: { kind: "everyone" },
          budget_minor: 500_000,
          currency: "NGN",
          starts_at: "",
          ends_at: "",
        }),
      ),
    ).toBe("budget_too_low");
  });

  it("validates a draft: budget, audience and dates", () => {
    expect(
      code(() => store.create("amara.designs", input({ budget_minor: 100 }))),
    ).toBe("budget_too_low");
    expect(
      code(() =>
        store.create(
          "amara.designs",
          input({ audience: { kind: "interests" } }),
        ),
      ),
    ).toBe("audience_invalid");
    expect(
      code(() =>
        store.create(
          "amara.designs",
          input({ starts_at: new Date(clock - DAY).toISOString() }),
        ),
      ),
    ).toBe("validation_failed");
    expect(
      code(() => store.create("amara.designs", input({ currency: "XYZ" }))),
    ).toBe("currency_unsupported");
  });

  it("submit, review, pay with VAT on top, then it is scheduled", () => {
    const draft = store.create("amara.designs", input());
    expect(draft.status).toBe("draft");
    expect(store.submit("amara.designs", draft.id).status).toBe("in_review");
    expect(code(() => store.pay("amara.designs", draft.id))).toBe(
      "campaign_not_approved",
    );
    clock += REVIEW_DELAY_MS + 1;
    expect(store.campaign("amara.designs", draft.id).status).toBe("approved");
    const checkout = store.pay("amara.designs", draft.id);
    expect(checkout.checkout.amount_minor).toBe(1_343_750);
    const paid = store.verifyPayment(
      "amara.designs",
      draft.id,
      checkout.checkout.reference,
    );
    expect(paid.status).toBe("scheduled");
    expect(paid.paid).toBe(true);
    const receipt = store.receipts("amara.designs", null, 10).items[0];
    expect(receipt.amount_minor).toBe(1_343_750);
    expect(receipt.vat_minor).toBe(93_750);
  });

  it("a headline that breaks the rules is rejected with a reason", () => {
    const draft = store.create(
      "amara.designs",
      input({
        creative: {
          kind: "promoted_post",
          post_id: "p1",
          headline: "reject me",
        },
      }),
    );
    store.submit("amara.designs", draft.id);
    clock += REVIEW_DELAY_MS + 1;
    const after = store.campaign("amara.designs", draft.id);
    expect(after.status).toBe("rejected");
    expect(after.creative.rejection_reason).toBe("not_fashion");
  });

  it("pause, resume and end move the status and end refunds the remainder", () => {
    expect(store.pause("amara.designs", "camp-ankara-suit").status).toBe(
      "paused",
    );
    expect(store.resume("amara.designs", "camp-ankara-suit").status).toBe(
      "active",
    );
    const ended = store.end("amara.designs", "camp-ankara-suit");
    expect(ended.status).toBe("ended");
    expect(ended.remaining_minor).toBe(0);
    expect(code(() => store.pause("amara.designs", "camp-ankara-suit"))).toBe(
      "campaign_not_editable",
    );
  });

  it("adds budget as a second charge on the same campaign", () => {
    expect(
      code(() =>
        store.update("amara.designs", "camp-aso-oke", {
          budget_minor: 1_750_000,
        }),
      ),
    ).toBe("budget_too_low");
    const c = store.update("amara.designs", "camp-aso-oke", {
      budget_minor: 2_500_000,
    });
    expect(c.pending_budget_minor).toBe(2_500_000);
    const checkout = store.pay("amara.designs", "camp-aso-oke");
    expect(checkout.checkout.amount_minor).toBe(1_343_750);
    const settled = store.verifyPayment(
      "amara.designs",
      "camp-aso-oke",
      checkout.checkout.reference,
    );
    expect(settled.budget_minor).toBe(2_500_000);
    expect(settled.pending_budget_minor).toBeUndefined();
  });

  it("a currency whose provider has no keys cannot be paid yet", () => {
    const draft = store.create(
      "amara.designs",
      input({ currency: "GBP", budget_minor: 800 }),
    );
    store.submit("amara.designs", draft.id);
    clock += REVIEW_DELAY_MS + 1;
    expect(code(() => store.pay("amara.designs", draft.id))).toBe(
      "provider_unavailable",
    );
  });

  it("reports seven days and the totals", () => {
    const r = store.report("amara.designs", "camp-ankara-suit");
    expect(r.rows).toHaveLength(7);
    expect(r.totals.reach).toBe(680);
    expect(r.totals.saves).toBe(14);
  });

  it("a rate card with no currency asked is in the profile country's, like the API", () => {
    resetStore();
    try {
      // amara.designs' profile is in Nigeria.
      expect(store.rateCard("amara.designs").currency).toBe("NGN");
      expect(store.rateCard("amara.designs", undefined, "GB").currency).toBe(
        "NGN",
      );
      expect(store.rateCard("amara.designs", "usd").currency).toBe("USD");
      const account = getStore().accountByUsername("amara.designs");
      // No profile country: the region's priced currency, else none.
      account.profile_location = null;
      expect(store.rateCard("amara.designs", undefined, "GB").currency).toBe(
        "GBP",
      );
      const none = store.rateCard("amara.designs", undefined, "JP");
      expect(none.currency).toBe("");
      expect(none.placements).toEqual([]);
      expect(none.supported_currencies.length).toBeGreaterThan(0);
      expect(store.rateCard("amara.designs").currency).toBe("");
      // A profile country ads are not priced in falls through to the region.
      account.profile_location = { city: "Tokyo", state: "", country: "JP" };
      expect(store.rateCard("amara.designs", undefined, "US").currency).toBe(
        "USD",
      );
    } finally {
      resetStore();
    }
  });

  it("an unknown campaign is 404", () => {
    expect(code(() => store.campaign("amara.designs", "nope"))).toBe(
      "not_found",
    );
  });
});
