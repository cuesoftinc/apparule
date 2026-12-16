import type { RatingSummary } from "./review";

// DESIGNER_PROFILE + earnings entities — data-model.md §5, §6.5 (PAYOUT),
// pages.md B9 (EarningsSummary + TransactionRow).

export interface DesignerProfile {
  id: string;
  account_id: string;
  username: string;
  display_name: string;
  bio: string;
  avatar_url: string | null;
  /** Staff verified this account's press or buyer role (R122); omitted when false. */
  press_verified?: boolean;
  buyer_verified?: boolean;
  /** Paystack provider ref + KYC state. */
  payout_account: {
    provider_ref: string | null;
    bank_name: string | null;
    account_last4: string | null;
    kyc_state: "none" | "pending" | "verified" | "lapsed";
    /** How this designer is paid, by the profile's country (own account only). */
    route?: PayoutRoute;
    country?: string;
    /** Stripe Connect status; only on the stripe route. */
    connect?: ConnectStatus;
  };
  verified: boolean;
  location: { city: string; state: string; country: string } | null;
  followers_count: number;
  following_count: number;
  posts_count: number;
  /** The designer's average and count of reviews. */
  rating?: RatingSummary;
}

export interface Payout {
  id: string;
  designer_id: string;
  request_id: string;
  amount_cents: number;
  currency: string;
  provider_transfer_ref: string;
  state: "pending" | "paid" | "failed";
  created_at: string;
}

/** One row in the earnings transaction list (pages.md B9). */
export interface EarningsEntry {
  id: string;
  kind: "payout" | "escrow_held" | "escrow_frozen" | "fee_line" | "refund";
  /** Positive amounts in kobo/cents; fee lines are negative. */
  amount_cents: number;
  currency: string;
  /** The order the row belongs to; the row opens it when present. */
  request_id?: string;
  /** Item or payout name for the row's first line; absent on older mocks. */
  label?: string;
  /** Human display reference, e.g. "#APR-1058". */
  order_number: string;
  provider_ref: string | null;
  /**
   * On a payout the provider has not finished: "sent" when Paystack accepted the transfer and it lands the next
   * working day (it is in the balance), "pending" when it is held for an OTP and not sent, "failed" when the transfer died and no money left.
   */
  state?: "sent" | "pending" | "failed";
  /** On a held payment of a shipped order: when it releases if the shopper does nothing. */
  release_at?: string | null;
  created_at: string;
}

export interface Earnings {
  /** Released balance available for payout withdrawals. */
  balance_cents: number;
  /** Pending escrow (held payments not yet released). */
  pending_cents: number;
  /** Held on orders under dispute until support decides. */
  frozen_cents?: number;
  currency: string;
  transactions: EarningsEntry[];
}

/**
 * GET /designer/banks (api.md §2.12): the designer's own country (ISO 3166,
 * "" when the profile names none), whether a payout account can be added
 * there today, and the provider's banks when it can.
 */
export type PayoutRoute = "paystack" | "stripe" | "none";

/** Stripe Connect Express account as Stripe last reported it. */
export interface ConnectStatus {
  state: "none" | "pending" | "needs_info" | "active";
  /** What Stripe still asks for, as Stripe names it. */
  due: string[];
}

export interface PayoutBanks {
  country: string;
  available: boolean;
  /** How a designer in this country is paid; banks are listed for paystack only. */
  route?: PayoutRoute;
  items: { code: string; name: string; country: string }[];
}
