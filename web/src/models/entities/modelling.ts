// Account roles, model portfolios, bookings and model tags (contract: organisers and models).
import type { AccountRole } from "./account";
import type { AccountRef } from "./reel";

export type { AccountRole };

export const ACCOUNT_ROLES: AccountRole[] = ["organiser", "model"];

export interface ModelSizes {
  bust_cm?: number | null;
  waist_cm?: number | null;
  hip_cm?: number | null;
  shoe_eu?: number | null;
  dress?: string | null;
}

export type PortfolioKind = "walk" | "shoot";

export interface PortfolioItem {
  id: string;
  kind: PortfolioKind;
  title: string;
  occurred_on: string;
  event_id: string | null;
  media_id: string | null;
  /** Picture shown on the 3:4 portfolio tile. */
  media_url?: string | null;
  created_at?: string;
}

export interface PortfolioWrite {
  kind: PortfolioKind;
  title: string;
  occurred_on: string;
  event_id?: string | null;
  media_id?: string | null;
  media_url?: string | null;
}

/** One tile of the discovery grid (GET /models). */
export interface ModelSummary {
  person: AccountRef;
  headline: string;
  city: string | null;
  height_cm: number | null;
  bookable: boolean;
  cover_url: string | null;
  walks_count?: number;
  shoots_count?: number;
}

/** GET /models/{username}. */
export interface ModelProfile {
  person: AccountRef;
  headline: string;
  bio: string;
  height_cm: number | null;
  sizes: ModelSizes;
  city: string | null;
  bookable: boolean;
  rate_note?: string;
  walks_count: number;
  shoots_count: number;
  portfolio: PortfolioItem[];
  tagged_posts_count: number;
  my_booking_open: boolean;
}

/** GET and PUT /me/model-profile. */
export interface MyModelProfile {
  headline: string;
  bio: string;
  height_cm: number | null;
  sizes: ModelSizes;
  city: string | null;
  bookable: boolean;
  rate_note: string;
  portfolio: PortfolioItem[];
}

export type ModelProfileWrite = Omit<MyModelProfile, "portfolio">;

/** A look the model is tagged in (GET /models/{username}/tagged-posts). */
export interface TaggedPost {
  id: string;
  cover_url: string | null;
  caption: string;
  designer: AccountRef;
  created_at: string;
}

export type BookingState = "pending" | "accepted" | "declined" | "cancelled";
export type BookingSide = "model" | "requester";

export interface BookingEvent {
  id: string;
  title: string;
}

export interface ModelBooking {
  id: string;
  state: BookingState;
  starts_on: string;
  ends_on: string;
  note: string;
  rate_offer_minor: number | null;
  currency: string | null;
  model: AccountRef;
  requester: AccountRef;
  event: BookingEvent | null;
  created_at?: string;
}

export interface BookingWrite {
  starts_on: string;
  ends_on?: string;
  event_id?: string | null;
  note?: string;
  rate_offer_minor?: number | null;
  currency?: string | null;
}

/** The most models one look can tag. */
export const MAX_MODEL_TAGS = 5;
