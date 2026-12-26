// Ads mock store — the TEST_MODE stand-in for api.md §2.10. Its own module
// singleton beside the main store. Campaigns belong to one advertiser (a
// designer profile); only amara.designs starts with campaigns, so another
// designer shows the empty state and a customer account has no access.
import { publicAsset } from "@/lib/public-asset";
import type {
  AdAudience,
  AdCampaign,
  AdCampaignInput,
  AdCampaignPatch,
  AdCheckout,
  AdEstimate,
  AdEstimateRequest,
  AdPlacement,
  AdRateCard,
  AdReceipt,
  AdReport,
  AdStatus,
} from "@/models/entities/ads";
import type { Page } from "@/lib/api";
import { adVat, type AdVat } from "@/lib/ads-vat";
import { currencyOfCountry } from "@/models/entities/reference";
import { MOCK_COUNTRIES } from "./countries";
import { MockApiError } from "./http";
import { getStore } from "./store";

/** A receipt's VAT line as the API writes it (AdVat: rate_bps, amount_minor, reason). */
function receiptVat(vat: AdVat) {
  return {
    rate_bps: vat.rate_bp,
    amount_minor: vat.vat_minor,
    reason:
      vat.rate_bp === 0
        ? "Zero-rated export of services: advertiser outside Nigeria"
        : "VAT at 7.5% for advertisers in Nigeria",
  };
}

const DAY = 86_400_000;
const HOUR = 3_600_000;
/** An approval lands this long after the submit (the real review is minutes). */
export const REVIEW_DELAY_MS = 3_000;

interface CurrencyRates {
  feed: number;
  story: number;
  minFeed: number;
  minStory: number;
  provider: "paystack" | "stripe";
  available: boolean;
}

const RATES: Record<string, CurrencyRates> = {
  NGN: {
    feed: 250_000,
    story: 300_000,
    minFeed: 1_250_000,
    minStory: 1_500_000,
    provider: "paystack",
    available: true,
  },
  USD: {
    feed: 200,
    story: 240,
    minFeed: 1_000,
    minStory: 1_200,
    provider: "paystack",
    available: true,
  },
  GBP: {
    feed: 160,
    story: 190,
    minFeed: 800,
    minStory: 950,
    provider: "stripe",
    available: false,
  },
  EUR: {
    feed: 190,
    story: 230,
    minFeed: 950,
    minStory: 1_150,
    provider: "stripe",
    available: false,
  },
};

const AUDIENCE_SIZE: Record<AdAudience["kind"], number> = {
  everyone: 52_000,
  followers: 4_300,
  interests: 18_400,
};

interface Stored {
  campaign: AdCampaign;
  submitted_at: number | null;
  /** Daily reach for the report, Monday first. */
  daily_reach: number[];
  reached: number;
  clicks: number;
  saves: number;
  headline_flag: boolean;
}

const img = (n: string) => publicAsset(`/demo/outfit-${n}.jpg`);

function seedCampaigns(now: number): Stored[] {
  const make = (
    id: string,
    name: string,
    status: AdStatus,
    thumb: string,
    spent: number,
    extra: Partial<AdCampaign> = {},
    stats: { reached: number; clicks: number; saves: number } = {
      reached: 0,
      clicks: 0,
      saves: 0,
    },
    daily: number[] = [0, 0, 0, 0, 0, 0, 0],
  ): Stored => ({
    campaign: {
      id,
      name,
      status,
      placements: ["feed", "story"],
      audience: {
        kind: "interests",
        regions: [{ country: "NG", city: "Lagos" }],
        style_tags: ["Ankara", "Aso Oke"],
        age_range: { min: 18, max: 45 },
      },
      creative: {
        kind: "promoted_post",
        post_id: `post-${id}`,
        media_url: thumb,
        headline: name,
        cta: "view_look",
        review_state: "approved",
      },
      currency: "NGN",
      budget_minor: 1_250_000,
      spent_minor: spent,
      remaining_minor: 1_250_000 - spent,
      cpm_minor: { feed: 250_000, story: 300_000 },
      starts_at: new Date(now - 4 * DAY).toISOString(),
      ends_at: new Date(now + 3 * DAY).toISOString(),
      paid: status !== "draft" && status !== "in_review",
      created_at: new Date(now - 6 * DAY).toISOString(),
      ...extra,
    },
    submitted_at: null,
    daily_reach: daily,
    ...stats,
    headline_flag: false,
  });
  return [
    make(
      "camp-ankara-suit",
      "Ankara Suit Promotion",
      "active",
      img("w10"),
      840_000,
      {},
      { reached: 680, clicks: 40, saves: 14 },
      [90, 130, 190, 150, 210, 70, 40],
    ),
    make(
      "camp-aso-oke",
      "Aso Oke Agbada",
      "active",
      img("w00"),
      840_000,
      {},
      { reached: 1000, clicks: 60, saves: 22 },
      [100, 160, 230, 190, 380, 120, 60],
    ),
    make("camp-iro-buba", "Iro and Buba Set", "scheduled", img("w14"), 0, {
      starts_at: new Date(now + 4 * DAY).toISOString(),
      ends_at: new Date(now + 11 * DAY).toISOString(),
    }),
    make(
      "camp-lace-kaftan",
      "Lace Kaftan Edit",
      "paused",
      img("w15"),
      420_000,
      { paused_reason: "advertiser" },
      { reached: 340, clicks: 20, saves: 6 },
      [40, 70, 110, 80, 120, 50, 30],
    ),
    make(
      "camp-blue-gown",
      "Blue Ankara Gown",
      "ended",
      img("w05"),
      1_250_000,
      {
        starts_at: new Date(now - 14 * DAY).toISOString(),
        ends_at: new Date(now - 7 * DAY).toISOString(),
        remaining_minor: 0,
      },
      { reached: 940, clicks: 52, saves: 18 },
      [80, 140, 210, 170, 320, 110, 60],
    ),
    make(
      "camp-peplum-top",
      "Peplum Top Launch",
      "ended",
      img("w16"),
      1_250_000,
      {
        starts_at: new Date(now - 40 * DAY).toISOString(),
        ends_at: new Date(now - 33 * DAY).toISOString(),
        remaining_minor: 0,
      },
      { reached: 740, clicks: 40, saves: 9 },
      [60, 110, 150, 120, 190, 70, 40],
    ),
  ];
}

function seedReceipts(now: number): AdReceipt[] {
  const day = (d: number) => new Date(now - d * DAY).toISOString();
  const row = (
    id: string,
    number: string,
    campaign_id: string,
    campaign_name: string,
    days: number,
    amount: number,
  ): AdReceipt => ({
    id,
    number,
    campaign_id,
    campaign_name,
    amount_minor: amount,
    currency: "NGN",
    vat: receiptVat(adVat(amount, "NG")),
    provider: "paystack",
    provider_reference: `adc_${id}`,
    issued_at: day(days),
  });
  return [
    row(
      "r1",
      "R-2041",
      "camp-ankara-suit",
      "Ankara Suit Promotion",
      2,
      1_250_000,
    ),
    row("r2", "R-2043", "camp-aso-oke", "Aso Oke Agbada", 5, 1_250_000),
    row("r3", "R-2038", "camp-iro-buba", "Iro and Buba Set", 8, 1_250_000),
    row("r4", "R-2031", "camp-lace-kaftan", "Lace Kaftan Edit", 14, 1_250_000),
    row(
      "r5",
      "R-2027",
      "camp-ankara-suit",
      "Ankara Suit Promotion",
      21,
      2_500_000,
    ),
  ];
}

const KEY = Symbol.for("apparule.mock.ads-store");

export class AdsStore {
  private byAdvertiser = new Map<string, Stored[]>();
  private receiptsBy = new Map<string, AdReceipt[]>();
  private counter = 100;
  private receiptCounter = 2050;

  constructor(readonly now: () => number = () => Date.now()) {
    const seededAt = this.now();
    this.byAdvertiser.set("amara.designs", seedCampaigns(seededAt));
    this.receiptsBy.set("amara.designs", seedReceipts(seededAt));
  }

  // -- access ---------------------------------------------------------------

  /** Designer accounts only; a minor never sees ads (D72). */
  /**
   * A campaign as the API answers it (service.adOut): every field the struct
   * always sends, with the VAT line and the total the budget comes to.
   */
  private out(username: string, c: AdCampaign): AdCampaign {
    const country =
      getStore().accountByUsername(username).profile_location?.country;
    const vat = adVat(c.budget_minor, country);
    return JSON.parse(
      JSON.stringify({
        daily_cap_minor: null,
        frequency_cap_per_day: 3,
        ...c,
        vat: receiptVat(vat),
        total_minor: vat.total_minor,
      }),
    );
  }

  private advertiser(username: string) {
    const account = getStore().accountByUsername(username);
    if (account.age_band === "13_17") {
      throw new MockApiError("forbidden", "Ads are not available", 403, {
        reason: "minor",
      });
    }
    if (!account.designer.enabled) {
      throw new MockApiError("forbidden", "Ads are for designers", 403, {
        reason: "designer_required",
      });
    }
    return account;
  }

  private list(username: string): Stored[] {
    let rows = this.byAdvertiser.get(username);
    if (!rows) {
      rows = [];
      this.byAdvertiser.set(username, rows);
    }
    return rows;
  }

  private find(username: string, id: string): Stored {
    this.advertiser(username);
    const found = this.list(username).find((s) => s.campaign.id === id);
    if (!found) {
      throw new MockApiError("not_found", "Campaign not found", 404);
    }
    this.settleReview(found);
    return found;
  }

  /** An in-review campaign is decided REVIEW_DELAY_MS after its submit. */
  private settleReview(stored: Stored) {
    const c = stored.campaign;
    if (c.status !== "in_review" || stored.submitted_at === null) return;
    if (this.now() - stored.submitted_at < REVIEW_DELAY_MS) return;
    if (stored.headline_flag) {
      c.status = "rejected";
      c.creative = {
        ...c.creative,
        review_state: "rejected",
        rejection_reason: "not_fashion",
      };
    } else {
      c.status = "approved";
      c.creative = { ...c.creative, review_state: "approved" };
    }
  }

  // -- rate card and estimate ----------------------------------------------

  /**
   * Like the API: the card in the currency asked for, `422
   * currency_unsupported` for one ads are not sold in. With no currency, the
   * card is in the profile country's currency, else that of [region], when
   * ads are priced in it; otherwise it names none and lists the currencies to
   * pick (none assumed).
   */
  rateCard(
    username: string,
    currency?: string,
    region?: string | null,
  ): AdRateCard {
    const account = this.advertiser(username);
    const supported_currencies = Object.entries(RATES).map(([c, v]) => ({
      currency: c,
      provider: v.provider,
      available: v.available,
    }));
    const code =
      (currency ?? "").trim().toUpperCase() ||
      ([account.profile_location?.country, region]
        .map((place) => currencyOfCountry(MOCK_COUNTRIES, place))
        .find((c): c is string => c !== null && c in RATES) ??
        "");
    if (!code) {
      return {
        currency: "",
        supported_currencies,
        placements: [],
        min_budget_minor: 0,
      };
    }
    const r = RATES[code];
    if (!r) {
      throw new MockApiError(
        "currency_unsupported",
        "That currency isn't available for ads",
        422,
        { field: "currency" },
      );
    }
    return {
      currency: code,
      supported_currencies,
      placements: [
        { placement: "feed", cpm_minor: r.feed, min_budget_minor: r.minFeed },
        {
          placement: "story",
          cpm_minor: r.story,
          min_budget_minor: r.minStory,
        },
      ],
      min_budget_minor: r.minFeed,
    };
  }

  private minBudget(currency: string, placements: AdPlacement[]): number {
    const r = RATES[currency];
    return placements.includes("story") ? r.minStory : r.minFeed;
  }

  estimate(username: string, body: AdEstimateRequest): AdEstimate {
    this.advertiser(username);
    const r = RATES[body.currency];
    if (!r) {
      throw new MockApiError(
        "currency_unsupported",
        "Unsupported currency",
        422,
      );
    }
    const cpm = body.placements.includes("feed") ? r.feed : r.story;
    const min = this.minBudget(body.currency, body.placements);
    if (body.budget_minor < min) {
      throw new MockApiError("budget_too_low", "Budget is too low", 422, {
        min_budget_minor: min,
      });
    }
    const nominal = Math.round((body.budget_minor / cpm) * 1000);
    const size = AUDIENCE_SIZE[body.audience.kind] ?? 18_400;
    const reachNominal = Math.min(size, Math.round(nominal / 5));
    return {
      impressions: {
        low: Math.round(nominal * 0.75),
        high: Math.round(nominal * 1.25),
      },
      reach:
        reachNominal < 1000
          ? { under: 1000 }
          : {
              low: Math.round(reachNominal * 0.75),
              high: Math.round(reachNominal * 1.25),
            },
      cpm_minor: { feed: r.feed, story: r.story },
      audience_size: size,
    };
  }

  // -- campaigns ------------------------------------------------------------

  campaigns(
    username: string,
    status: AdStatus | null,
    cursor: string | null,
    limit: number,
  ): Page<AdCampaign> {
    this.advertiser(username);
    const rows = this.list(username);
    rows.forEach((s) => this.settleReview(s));
    const filtered = rows
      .map((s) => s.campaign)
      .filter((c) => (status ? c.status === status : true));
    const offset = cursor ? Number(cursor) || 0 : 0;
    const slice = filtered.slice(offset, offset + limit);
    const next = offset + limit;
    return {
      items: slice.map((c) => this.out(username, c)),
      next_cursor: next < filtered.length ? String(next) : null,
    };
  }

  campaign(username: string, id: string): AdCampaign {
    return this.out(username, this.find(username, id).campaign);
  }

  private validateInput(
    input: Pick<
      AdCampaignInput,
      | "currency"
      | "placements"
      | "audience"
      | "budget_minor"
      | "starts_at"
      | "ends_at"
    >,
  ) {
    if (!RATES[input.currency]) {
      throw new MockApiError(
        "currency_unsupported",
        "Unsupported currency",
        422,
      );
    }
    const min = this.minBudget(input.currency, input.placements);
    if (input.budget_minor < min) {
      throw new MockApiError("budget_too_low", "Budget is too low", 422, {
        min_budget_minor: min,
      });
    }
    const a = input.audience;
    if (
      a.kind === "interests" &&
      !(a.style_tags?.length || a.regions?.length)
    ) {
      throw new MockApiError(
        "audience_invalid",
        "Pick a style or a region",
        422,
      );
    }
    const start = Date.parse(input.starts_at);
    const end = Date.parse(input.ends_at);
    if (
      !Number.isFinite(start) ||
      !Number.isFinite(end) ||
      start < this.now() + HOUR - 60_000 ||
      end <= start ||
      end - start > 30 * DAY
    ) {
      throw new MockApiError("validation_failed", "Check the dates", 422, {
        field: "dates",
      });
    }
  }

  create(username: string, input: AdCampaignInput): AdCampaign {
    this.advertiser(username);
    this.validateInput(input);
    const id = `camp-${(this.counter += 1)}`;
    const flag = /reject/i.test(input.creative.headline ?? "");
    const stored: Stored = {
      campaign: {
        id,
        name: input.name,
        status: "draft",
        placements: input.placements,
        audience: input.audience,
        creative: { ...input.creative, review_state: "pending" },
        currency: input.currency,
        budget_minor: input.budget_minor,
        spent_minor: 0,
        remaining_minor: input.budget_minor,
        daily_cap_minor: input.daily_cap_minor ?? null,
        frequency_cap_per_day: input.frequency_cap_per_day,
        starts_at: input.starts_at,
        ends_at: input.ends_at,
        paid: false,
        created_at: new Date(this.now()).toISOString(),
      },
      submitted_at: null,
      daily_reach: [0, 0, 0, 0, 0, 0, 0],
      reached: 0,
      clicks: 0,
      saves: 0,
      headline_flag: flag,
    };
    this.list(username).unshift(stored);
    return this.out(username, stored.campaign);
  }

  update(username: string, id: string, patch: AdCampaignPatch): AdCampaign {
    const stored = this.find(username, id);
    const c = stored.campaign;
    if (c.status === "draft" || c.status === "rejected") {
      this.validateInput({
        currency: c.currency,
        placements: patch.placements ?? c.placements,
        audience: patch.audience ?? c.audience,
        budget_minor: patch.budget_minor ?? c.budget_minor,
        starts_at: patch.starts_at ?? c.starts_at,
        ends_at: patch.ends_at ?? c.ends_at,
      });
      Object.assign(c, patch);
      if (patch.creative) {
        c.creative = { ...patch.creative, review_state: "pending" };
        stored.headline_flag = /reject/i.test(patch.creative.headline ?? "");
      }
      if (c.status === "rejected") c.status = "draft";
      c.remaining_minor = c.budget_minor - c.spent_minor;
      return this.out(username, c);
    }
    const live: AdStatus[] = [
      "scheduled",
      "active",
      "paused",
      "budget_used",
      "approved",
    ];
    if (!live.includes(c.status) || patch.audience || patch.creative) {
      throw new MockApiError(
        "campaign_not_editable",
        "This campaign cannot be edited",
        409,
      );
    }
    if (patch.budget_minor !== undefined) {
      const extra = patch.budget_minor - c.budget_minor;
      const min = RATES[c.currency].minFeed;
      if (extra < min) {
        throw new MockApiError("budget_too_low", "Budget is too low", 422, {
          min_budget_minor: min,
        });
      }
      c.pending_budget_minor = patch.budget_minor;
    }
    if (patch.name) c.name = patch.name;
    if (patch.ends_at && Date.parse(patch.ends_at) > Date.parse(c.ends_at)) {
      c.ends_at = patch.ends_at;
    }
    return this.out(username, c);
  }

  remove(username: string, id: string): void {
    const stored = this.find(username, id);
    if (stored.campaign.status !== "draft") {
      throw new MockApiError(
        "campaign_not_editable",
        "Only a draft can be deleted",
        409,
      );
    }
    const rows = this.list(username);
    rows.splice(rows.indexOf(stored), 1);
  }

  submit(username: string, id: string): AdCampaign {
    const stored = this.find(username, id);
    if (stored.campaign.status !== "draft") {
      throw new MockApiError(
        "campaign_not_editable",
        "Only a draft can be submitted",
        409,
      );
    }
    stored.campaign.status = "in_review";
    stored.submitted_at = this.now();
    return this.out(username, stored.campaign);
  }

  // -- payment --------------------------------------------------------------

  /** The charge for a campaign now: the whole budget, or a pending top-up. */
  private chargeMinor(c: AdCampaign): number {
    return c.pending_budget_minor !== undefined
      ? c.pending_budget_minor - c.budget_minor
      : c.budget_minor;
  }

  pay(username: string, id: string): AdCheckout {
    const account = this.advertiser(username);
    const stored = this.find(username, id);
    const c = stored.campaign;
    const topUp = c.pending_budget_minor !== undefined;
    if (!topUp && c.status !== "approved") {
      throw new MockApiError(
        "campaign_not_approved",
        "The campaign is not approved yet",
        409,
      );
    }
    const rate = RATES[c.currency];
    if (!rate.available) {
      throw new MockApiError(
        "provider_unavailable",
        "Payment is not available for this currency yet",
        502,
      );
    }
    const vat = adVat(this.chargeMinor(c), account.profile_location?.country);
    return {
      campaign: this.out(username, c),
      checkout: {
        provider: rate.provider,
        reference: `adc_${id}_${this.now().toString(36)}`,
        amount_minor: vat.total_minor,
        currency: c.currency,
        email: account.email,
      },
    };
  }

  verifyPayment(username: string, id: string, reference: string): AdCampaign {
    const account = this.advertiser(username);
    const stored = this.find(username, id);
    const c = stored.campaign;
    if (!reference.startsWith("adc_")) {
      throw new MockApiError("validation_failed", "Unknown reference", 422);
    }
    const charge = this.chargeMinor(c);
    const vat = adVat(charge, account.profile_location?.country);
    if (c.pending_budget_minor !== undefined) {
      c.budget_minor = c.pending_budget_minor;
      c.remaining_minor = c.budget_minor - c.spent_minor;
      delete c.pending_budget_minor;
      if (c.status === "budget_used") c.status = "active";
    } else {
      c.paid = true;
      c.status = Date.parse(c.starts_at) > this.now() ? "scheduled" : "active";
    }
    const receipts = this.receiptsBy.get(username) ?? [];
    this.receiptsBy.set(username, receipts);
    receipts.unshift({
      id: `r${(this.receiptCounter += 1)}`,
      number: `R-${this.receiptCounter}`,
      campaign_id: c.id,
      campaign_name: c.name,
      amount_minor: vat.total_minor - vat.vat_minor,
      currency: c.currency,
      vat: receiptVat(vat),
      provider: RATES[c.currency].provider,
      provider_reference: reference,
      issued_at: new Date(this.now()).toISOString(),
    });
    return this.out(username, c);
  }

  // -- life -----------------------------------------------------------------

  private transition(
    username: string,
    id: string,
    from: AdStatus[],
    to: AdStatus,
  ): AdCampaign {
    const stored = this.find(username, id);
    const c = stored.campaign;
    if (!from.includes(c.status)) {
      throw new MockApiError(
        "campaign_not_editable",
        "This campaign cannot change that way",
        409,
      );
    }
    c.status = to;
    if (to === "paused") c.paused_reason = "advertiser";
    else delete c.paused_reason;
    if (to === "ended" || to === "cancelled") c.remaining_minor = 0;
    return this.out(username, c);
  }

  pause(username: string, id: string) {
    return this.transition(username, id, ["active"], "paused");
  }
  resume(username: string, id: string) {
    return this.transition(username, id, ["paused"], "active");
  }
  end(username: string, id: string) {
    return this.transition(
      username,
      id,
      ["active", "paused", "scheduled", "budget_used"],
      "ended",
    );
  }
  cancel(username: string, id: string) {
    return this.transition(
      username,
      id,
      ["approved", "scheduled"],
      "cancelled",
    );
  }

  // -- report and receipts --------------------------------------------------

  report(username: string, id: string): AdReport {
    const stored = this.find(username, id);
    const c = stored.campaign;
    // The last seven days, the oldest first, ending today.
    const today = Date.UTC(
      new Date(this.now()).getUTCFullYear(),
      new Date(this.now()).getUTCMonth(),
      new Date(this.now()).getUTCDate(),
    );
    const reachTotal = stored.daily_reach.reduce((a, b) => a + b, 0) || 1;
    const rows = stored.daily_reach.map((reach, i) => ({
      day: new Date(today - (6 - i) * DAY).toISOString().slice(0, 10),
      reach,
      impressions: reach * 3,
      // The day's share of the clicks and spend, by its reach.
      clicks: Math.round((stored.clicks * reach) / reachTotal),
      spend_minor: Math.round((c.spent_minor * reach) / reachTotal),
    }));
    const impressions = stored.reached * 3;
    return {
      campaign_id: c.id,
      from: rows[0]!.day,
      to: rows[rows.length - 1]!.day,
      totals: {
        impressions,
        reach: stored.reached,
        clicks: stored.clicks,
        saves: stored.saves,
        ctr: impressions > 0 ? stored.clicks / impressions : 0,
        spend_minor: c.spent_minor,
        avg_frequency: stored.reached > 0 ? impressions / stored.reached : 0,
        remaining_minor: c.remaining_minor,
        currency: c.currency,
      },
      rows,
    };
  }

  receipts(
    username: string,
    cursor: string | null,
    limit: number,
  ): Page<AdReceipt> {
    this.advertiser(username);
    const all = this.receiptsBy.get(username) ?? [];
    const offset = cursor ? Number(cursor) || 0 : 0;
    const slice = all.slice(offset, offset + limit);
    const next = offset + limit;
    return {
      items: slice.map((r) => ({ credit_minor: 0, ...r })),
      next_cursor: next < all.length ? String(next) : null,
    };
  }
}

type Holder = { [KEY]?: AdsStore };

export function getAdsStore(): AdsStore {
  const holder = globalThis as unknown as Holder;
  holder[KEY] ??= new AdsStore();
  return holder[KEY];
}

export function resetAdsStore(): AdsStore {
  const holder = globalThis as unknown as Holder;
  holder[KEY] = new AdsStore();
  return holder[KEY];
}
