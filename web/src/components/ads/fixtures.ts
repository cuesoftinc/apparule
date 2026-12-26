// Ads fixtures for the component tests.
import { publicAsset } from "@/lib/public-asset";
import type {
  AdCampaign,
  AdEstimate,
  AdRateCard,
  AdReceipt,
  AdReport,
} from "@/models/entities/ads";

export const fixtureCampaign: AdCampaign = {
  id: "camp-ankara-suit",
  name: "Ankara Suit Promotion",
  status: "active",
  placements: ["feed", "story"],
  audience: {
    kind: "interests",
    regions: [{ country: "NG", city: "Lagos" }],
    style_tags: ["Ankara"],
  },
  creative: {
    kind: "promoted_post",
    post_id: "post-1",
    media_url: publicAsset("/demo/outfit-w10.jpg"),
    headline: "Ankara suit",
    cta: "view_look",
  },
  currency: "NGN",
  budget_minor: 1_250_000,
  spent_minor: 840_000,
  remaining_minor: 410_000,
  starts_at: "2026-12-02T09:00:00.000Z",
  ends_at: "2026-12-09T09:00:00.000Z",
  paid: true,
};

export const campaigns = (): AdCampaign[] => [
  fixtureCampaign,
  {
    ...fixtureCampaign,
    id: "camp-aso-oke",
    name: "Aso Oke Agbada",
    creative: {
      ...fixtureCampaign.creative,
      media_url: publicAsset("/demo/outfit-w00.jpg"),
    },
  },
  {
    ...fixtureCampaign,
    id: "camp-iro-buba",
    name: "Iro and Buba Set",
    status: "scheduled",
    spent_minor: 0,
    starts_at: "2026-12-10T09:00:00.000Z",
    ends_at: "2026-12-17T09:00:00.000Z",
  },
  {
    ...fixtureCampaign,
    id: "camp-lace-kaftan",
    name: "Lace Kaftan Edit",
    status: "paused",
    spent_minor: 420_000,
  },
  {
    ...fixtureCampaign,
    id: "camp-blue-gown",
    name: "Blue Ankara Gown",
    status: "ended",
    spent_minor: 1_250_000,
    remaining_minor: 0,
  },
];

export const fixtureReport = (
  reach = [90, 130, 190, 150, 210, 70, 40],
): AdReport => ({
  campaign_id: "camp-ankara-suit",
  totals: {
    impressions: 2040,
    reach: reach.reduce((a, b) => a + b, 0),
    clicks: 40,
    saves: 14,
    spend_minor: 840_000,
  },
  rows: reach.map((r, i) => ({
    day: i === 0 ? "2026-11-30" : `2026-12-0${i}`,
    reach: r,
  })),
});

export const fixtureRateCard: AdRateCard = {
  currency: "NGN",
  supported_currencies: [
    { currency: "NGN", provider: "paystack", available: true },
    { currency: "USD", provider: "paystack", available: true },
    { currency: "GBP", provider: "stripe", available: false },
    { currency: "EUR", provider: "stripe", available: false },
  ],
  placements: [
    { placement: "feed", cpm_minor: 250_000, min_budget_minor: 1_250_000 },
    { placement: "story", cpm_minor: 300_000, min_budget_minor: 1_500_000 },
  ],
  min_budget_minor: 1_250_000,
};

export const fixtureEstimate: AdEstimate = {
  impressions: { low: 3750, high: 6250 },
  reach: { low: 750, high: 1250 },
  cpm_minor: { feed: 250_000, story: 300_000 },
  audience_size: 18_400,
};

export const fixtureReceipt: AdReceipt = {
  id: "r1",
  number: "R-2041",
  campaign_id: "camp-ankara-suit",
  campaign_name: "Ankara Suit Promotion",
  amount_minor: 1_250_000,
  currency: "NGN",
  vat: { rate_bps: 750, amount_minor: 93_750, reason: "advertiser in Nigeria" },
  issued_at: "2026-12-04T10:00:00.000Z",
};
