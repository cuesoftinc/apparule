// AD entities — api/openapi.yaml `AdCampaign`, `AdCreative`, `AdAudience`,
// `AdEstimate`, `AdRateCard`, `AdReport`, `AdReceipt` (flows/ads.md, C37, C67).

export type AdStatus =
  | "draft"
  | "in_review"
  | "rejected"
  | "approved"
  | "scheduled"
  | "active"
  | "paused"
  | "budget_used"
  | "ended"
  | "cancelled";

export type AdPlacement = "feed" | "story";
export type AdCta = "view_look" | "request_look" | "view_profile";
export type AdAudienceKind = "everyone" | "followers" | "interests";
export type AdRejectionReason =
  | "not_fashion"
  | "unsafe"
  | "misleading"
  | "prohibited_product"
  | "text_policy"
  | "low_quality";

export interface AdRegion {
  /** ISO 3166-1 alpha-2 */
  country: string;
  state?: string;
  city?: string;
}

export interface AdAgeRange {
  min: number;
  max: number;
}

export interface AdAudience {
  kind: AdAudienceKind;
  regions?: AdRegion[];
  style_tags?: string[];
  /** The designed Age Range select; the API holds the band at 18 and over. */
  age_range?: AdAgeRange;
}

export interface AdCreative {
  kind: "promoted_post" | "story_ad";
  post_id?: string;
  media_id?: string;
  media_url?: string;
  headline?: string;
  cta?: AdCta;
  review_state?: "pending" | "approved" | "rejected";
  rejection_reason?: AdRejectionReason;
}

export interface AdCampaign {
  id: string;
  name: string;
  status: AdStatus;
  paused_reason?:
    "advertiser" | "edit_in_review" | "reports" | "staff" | "dispute";
  placements: AdPlacement[];
  audience: AdAudience;
  creative: AdCreative;
  currency: string;
  budget_minor: number;
  spent_minor: number;
  remaining_minor?: number;
  pending_budget_minor?: number;
  daily_cap_minor?: number | null;
  frequency_cap_per_day?: number;
  cpm_minor?: { feed?: number; story?: number };
  starts_at: string;
  ends_at: string;
  paid?: boolean;
  created_at?: string;
}

export interface AdCampaignInput {
  name: string;
  creative: AdCreative;
  placements: AdPlacement[];
  audience: AdAudience;
  currency: string;
  budget_minor: number;
  daily_cap_minor?: number;
  frequency_cap_per_day?: number;
  starts_at: string;
  ends_at: string;
}

export type AdCampaignPatch = Partial<
  Pick<
    AdCampaignInput,
    | "name"
    | "creative"
    | "audience"
    | "budget_minor"
    | "daily_cap_minor"
    | "frequency_cap_per_day"
    | "starts_at"
    | "ends_at"
    | "placements"
  >
>;

export interface AdRateCardCurrency {
  currency: string;
  provider: "paystack" | "stripe";
  available: boolean;
}

export interface AdRateCard {
  currency: string;
  supported_currencies: AdRateCardCurrency[];
  placements: {
    placement: AdPlacement;
    cpm_minor: number;
    min_budget_minor?: number;
  }[];
  min_budget_minor?: number;
}

export interface AdEstimateRequest {
  placements: AdPlacement[];
  audience: AdAudience;
  budget_minor: number;
  currency: string;
  starts_at: string;
  ends_at: string;
}

export interface AdEstimate {
  impressions: { low: number; high: number };
  reach: { low: number; high: number } | { under: 1000 };
  cpm_minor: { feed?: number; story?: number };
  /** The audience the rule matches; shown on the Audience step. */
  audience_size?: number;
}

export interface AdCheckout {
  campaign: AdCampaign;
  checkout: {
    provider: "paystack" | "stripe";
    reference: string;
    amount_minor: number;
    currency: string;
    email?: string;
    public_key?: string;
  };
}

export interface AdReportTotals {
  impressions: number;
  reach: number;
  clicks: number;
  ctr?: number;
  saves?: number;
  spend_minor: number;
  remaining_minor?: number;
  avg_frequency?: number;
  currency?: string;
}

export interface AdReportRow {
  day: string;
  placement?: AdPlacement;
  impressions?: number;
  reach?: number;
  clicks?: number;
  spend_minor?: number;
}

export interface AdReport {
  campaign_id: string;
  from?: string;
  to?: string;
  totals: AdReportTotals;
  rows: AdReportRow[];
}

/** The VAT line of a receipt (API AdVat, C67). */
export interface AdReceiptVat {
  /** Basis points: 750 is 7.5%. */
  rate_bps: number;
  amount_minor: number;
  reason: string;
}

export interface AdReceipt {
  id: string;
  number: string;
  campaign_id: string;
  campaign_name?: string;
  /** The budget; VAT is its own line and the amount paid is the two. */
  amount_minor: number;
  currency: string;
  vat?: AdReceiptVat;
  provider?: "paystack" | "stripe" | "apple_iap" | "promo_credit";
  provider_reference?: string;
  issued_at: string;
  pdf_url?: string;
}
