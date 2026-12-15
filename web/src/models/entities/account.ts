// ACCOUNT + consent entities — data-model.md §2.
import type { MeasurementTemplate } from "./measurement";

/** Optional, self-attested location (X-10 tier 1). Sensitive PII — never logged. */
export interface ProfileLocation {
  city: string;
  state: string;
  country: string;
}

export interface ConsentRecord {
  document: "tos" | "privacy" | "capture" | "model_training";
  version: string;
  /** False for a withdrawal; the latest record of a document wins. */
  granted?: boolean;
  accepted_at: string;
}

/**
 * Per-event notification toggles (pages.md B7 Notifications sub-screen).
 * W3 addition ahead of the api.md contract — carried on the account so
 * `PATCH /me` persists them (deviation noted in the stage report).
 */
export interface NotificationPrefs {
  quotes: boolean;
  order_status: boolean;
  payouts: boolean;
  likes: boolean;
  comments: boolean;
  new_followers: boolean;
  messages: boolean;
  live_started: boolean;
  event_reminders: boolean;
  ads_and_offers: boolean;
}

/**
 * Privacy toggles (C-rulings 6 Nov 2026). Model training and share links are
 * opt-ins, off until switched on and withdrawable; nearby recommendations are
 * on until switched off. Carried on the account the way notification_prefs is.
 */
export interface PrivacyPrefs {
  nearby_recommendations: boolean;
  model_training: boolean;
  share_links: boolean;
  /** Shows the account on the guest list of an event it goes to; on until switched off. */
  appear_on_guest_lists: boolean;
}

/**
 * Where a 13 to 17 account's approval stands. Until `state` is `approved` the
 * account is held: it sees only Parent Approval, and the API refuses the rest.
 */
export interface ParentConsent {
  state: "pending" | "approved" | "declined";
  /** The newest link's address and send time; null when none was sent. */
  parent_email: string | null;
  /** The parent or guardian's name as the account gave it; null once forgotten. */
  parent_name?: string | null;
  sent_at: string | null;
  /** The newest link's expiry; `expired` once it no longer works. */
  expires_at: string | null;
  expired: boolean;
  /** Who declined; once set, a new link goes only to that address. */
  declined_by?: string | null;
}

/** What the age step sends: under 13 is always refused and never stored. */
export type AgeAnswer = "13_17" | "18_plus" | "under_13";

/** The parent or guardian's answer from the link. */
export type ConsentDecision = "approve" | "decline" | "withdraw";

/** The parent or guardian's page (POST /parent-consent/open). */
export interface ParentConsentLink {
  state: "pending" | "approved" | "declined" | "expired" | "replaced";
  child: { display_name: string; username: string };
  expires_at: string;
  decided_at: string | null;
  /** What approving lets the child do. */
  allows: string[];
  product: { name: string; maker: string };
}

/** What else an account can be besides a shopper (GET /me `roles`). */
export type AccountRole = "organiser" | "model" | "press" | "buyer";

/** The body the 3D models show: Woman, Man or the unisex body (R118). */
export type BodyChoice = "women" | "men" | "neutral";

export interface Account {
  id: string;
  google_sub: string;
  email: string;
  /** unique (case-insensitive), 3-30 chars [a-z0-9._]; rename max 1x/30d */
  username: string;
  display_name: string;
  /** At most 300 characters (api.md PATCH /me); absent on older mocks. */
  bio?: string;
  /** How the account signs in; absent on older mocks. */
  sign_in_method?: "google" | "apple" | "email";
  /** Set by the staff action restrict_messaging (data-model.md §2); null or absent when free. */
  messaging_restricted_until?: string | null;
  /** Set by PUT /me/age-band; null until answered; absent on older mocks. */
  age_band?: "13_17" | "18_plus" | null;
  /**
   * A 13 to 17 account's parent or guardian approval (api.md parent
   * consent); null or absent for every other account.
   */
  parent_consent?: ParentConsent | null;
  avatar_url: string | null;
  profile_location: ProfileLocation | null;
  deletion_state: "active" | "deletion_pending";
  designer: {
    enabled: boolean;
    kyc_complete: boolean;
    /** False for an account the API never pays (the store review account), which is offered no payout setup; absent on older mocks. */
    payouts_available?: boolean;
    /** Set while three escrow-timeout strikes in 90 days hold the designer's posts from new requests, until staff clear it. */
    paused_at?: string | null;
  };
  /** Organiser and model roles switched on; absent on older mocks. */
  roles?: AccountRole[];
  /** Staff flag gates the B7a moderation queue (A-6). W3 mock-ahead addition. */
  is_staff: boolean;
  /**
   * A-10 manual-entry template — surfaced from the self CUSTOMER
   * (data-model.md §2); carried on the account so PATCH /me persists it
   * (the notification_prefs mock-ahead pattern). Null until the manual
   * sheet's one-time chooser (or settings) sets it.
   */
  measurement_template: MeasurementTemplate | null;
  /**
   * The body the 3D models show (R118), set by onboarding and Settings. An
   * account that never chose reads its template's body, else neutral; absent
   * on older mocks, which read as that too.
   */
  body_choice?: BodyChoice;
  /** The length unit the account picked (cm or in); absent or null until it picks one. */
  measurement_unit?: "cm" | "in" | null;
  /** False until the account picks a body. Absent on older mocks. */
  body_chosen?: boolean;
  /**
   * True once the body step ended: a body chosen, or the step skipped, which
   * leaves body_chosen false so the first portrait asks. The step asks an
   * adult account while it is not true; absent on older APIs and mocks.
   */
  body_step_done?: boolean;
  /**
   * The interface language the account picked, which the server writes its
   * notifications, push and email in; null until it picks one or signs in
   * (the first sign-in takes the browser's); absent on older mocks.
   */
  language?: "en" | "fr" | "pt" | "sw" | "ar" | null;
  notification_prefs: NotificationPrefs;
  privacy_prefs: PrivacyPrefs;
  consent: ConsentRecord[];
  created_at: string;
}

/**
 * Whether the account is 13 to 17, so it cannot become a designer or add a
 * payout account (designers are 18 and over, as Live and Ads are). The shell
 * asks an unanswered account its age first, as Live does.
 */
export function designerAgeBlocked(
  account: Pick<Account, "age_band"> | null | undefined,
): boolean {
  return account?.age_band === "13_17";
}

/** Whether the API pays this account out: false means no payout setup is offered anywhere. */
export function payoutsAvailable(
  account: Pick<Account, "designer"> | null | undefined,
): boolean {
  return account?.designer.payouts_available !== false;
}

/** The body an account's 3D models show: its choice, else its template's body, else the unisex one. */
export function bodyChoiceOf(
  account: Pick<Account, "body_choice" | "measurement_template"> | null,
): BodyChoice {
  return account?.body_choice ?? account?.measurement_template ?? "neutral";
}
