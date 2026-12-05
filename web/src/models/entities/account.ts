// ACCOUNT + consent entities — data-model.md §2.
import type { MeasurementTemplate } from "./measurement";

/** Optional, self-attested location (X-10 tier 1). Sensitive PII — never logged. */
export interface ProfileLocation {
  city: string;
  state: string;
  country: string;
}

export interface ConsentRecord {
  document: "tos" | "privacy";
  version: string;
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
  social: boolean;
  payouts: boolean;
}

export interface Account {
  id: string;
  google_sub: string;
  email: string;
  /** unique (case-insensitive), 3-30 chars [a-z0-9._]; rename max 1x/30d */
  username: string;
  display_name: string;
  /** How the account signs in; absent on older mocks. */
  sign_in_method?: "google" | "apple" | "email";
  /** Set by PUT /me/age-band; null until answered; absent on older mocks. */
  age_band?: "13_17" | "18_plus" | null;
  avatar_url: string | null;
  profile_location: ProfileLocation | null;
  deletion_state: "active" | "deletion_pending";
  designer: {
    enabled: boolean;
    kyc_complete: boolean;
  };
  /** Staff flag gates the B7a moderation queue (A-6). W3 mock-ahead addition. */
  is_staff: boolean;
  /**
   * A-10 manual-entry template — surfaced from the self CUSTOMER
   * (data-model.md §2); carried on the account so PATCH /me persists it
   * (the notification_prefs mock-ahead pattern). Null until the manual
   * sheet's one-time chooser (or settings) sets it.
   */
  measurement_template: MeasurementTemplate | null;
  notification_prefs: NotificationPrefs;
  consent: ConsentRecord[];
  created_at: string;
}
