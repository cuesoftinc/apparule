// Account + consent repository — api.md §2 (auth & consent group) plus the
// B7 Account & data rights endpoints (export / delete-all).
import { apiFetch } from "@/lib/api";
import type { Locale } from "@/i18n/config";
import type {
  Account,
  AgeAnswer,
  BodyChoice,
  ConsentRecord,
  NotificationPrefs,
  ConsentDecision,
  ParentConsentLink,
  PrivacyPrefs,
  ProfileLocation,
} from "../entities/account";
import type { MeasurementTemplate } from "../entities/measurement";

export interface AccountPatch {
  username?: string;
  display_name?: string;
  bio?: string;
  profile_location?: ProfileLocation | null;
  notification_prefs?: Partial<NotificationPrefs>;
  privacy_prefs?: Partial<PrivacyPrefs>;
  /** The profile photo: an uploaded square image's media id, or null for the default silhouette. */
  avatar_media_id?: string | null;
  /** A-10 one-time chooser / settings edit — persists the manual field set. */
  measurement_template?: MeasurementTemplate;
  /** R118: the body the 3D models show; Woman, Man or the unisex body. */
  body_choice?: BodyChoice;
  /** R118: the body step was skipped; no body is chosen, so the first portrait asks. */
  body_step_skipped?: true;
  /** The length unit the person picked; the measurements PDF is written in it when an export names none. */
  measurement_unit?: "cm" | "in";
}

/** The API's defaults: a switch an older API leaves out reads as these, never as undefined. */
const NOTIFICATION_DEFAULTS: NotificationPrefs = {
  quotes: true,
  order_status: true,
  payouts: true,
  likes: true,
  comments: true,
  new_followers: true,
  messages: true,
  live_started: true,
  event_reminders: true,
  ads_and_offers: false,
};
const PRIVACY_DEFAULTS: PrivacyPrefs = {
  nearby_recommendations: true,
  model_training: false,
  share_links: false,
  appear_on_guest_lists: true,
};

export function withPrefDefaults(account: Account): Account {
  return {
    ...account,
    notification_prefs: {
      ...NOTIFICATION_DEFAULTS,
      ...account.notification_prefs,
    },
    privacy_prefs: { ...PRIVACY_DEFAULTS, ...account.privacy_prefs },
  };
}

export const accountRepo = {
  /** GET /api/v1/me — idempotent upsert on first login (flows/auth.md §3). */
  me: () => apiFetch<Account>("/v1/me").then(withPrefDefaults),

  /** The same read, asked as a probe on page load: a visitor with no session gets an empty 204 (no error in the console), which throws here. */
  restore: () =>
    apiFetch<Account | undefined>("/v1/me", {
      headers: { "x-session-probe": "1" },
    }).then((account) => {
      if (!account) throw new Error("signed out");
      return withPrefDefaults(account);
    }),

  /** PATCH /api/v1/me — username claim/rename (1x/30d) → 409 name_taken. */
  updateMe: (patch: AccountPatch) =>
    apiFetch<Account>("/v1/me", { method: "PATCH", json: patch }).then(
      withPrefDefaults,
    ),

  /** PATCH /api/v1/me/language — the interface language server text is written in. */
  setLanguage: (language: Locale) =>
    apiFetch<Account>("/v1/me/language", {
      method: "PATCH",
      json: { language },
    }).then(withPrefDefaults),

  /** GET /api/v1/consent */
  consent: () => apiFetch<ConsentRecord[]>("/v1/consent"),

  /** POST /api/v1/consent */
  recordConsent: (document: "tos" | "privacy", version: string) =>
    apiFetch<ConsentRecord>("/v1/consent", {
      method: "POST",
      json: { document, version },
    }),

  /** GET /api/v1/me/export — "Download my data" (data-model §4 rights). */
  exportData: () => apiFetch<Record<string, unknown>>("/v1/me/export"),

  /** POST /api/v1/me/deletion — delete-all request (confirm-gated in UI). */
  requestDeletion: () =>
    apiFetch<Account>("/v1/me/deletion", { method: "POST" }).then(
      withPrefDefaults,
    ),

  /**
   * PUT /api/v1/me/age-band — the age step. 13 to 17 sends the parent or
   * guardian's name and address, which the API emails a link to approve the
   * account. `under_13` is always refused (422 under_13) and stores nothing.
   */
  setAgeBand: (band: AgeAnswer, parent?: { name: string; email: string }) =>
    apiFetch<Account>("/v1/me/age-band", {
      method: "PUT",
      json:
        band === "13_17"
          ? {
              band,
              parent_consent: true,
              parent_email: parent?.email,
              parent_name: parent?.name,
            }
          : { band },
    }).then(withPrefDefaults),

  /** POST /api/v1/me/parent-consent — a new link that replaces the old. */
  sendParentConsent: (parent: { name: string; email: string }) =>
    apiFetch<Account>("/v1/me/parent-consent", {
      method: "POST",
      json: { parent_email: parent.email, parent_name: parent.name },
    }).then(withPrefDefaults),

  /**
   * POST /api/v1/parent-consent/open — the parent's page; no session. The
   * token goes in the body, never the URL, so no request log holds it.
   */
  parentConsentLink: (token: string) =>
    apiFetch<ParentConsentLink>("/v1/parent-consent/open", {
      method: "POST",
      json: { token },
    }),

  /**
   * POST /api/v1/parent-consent/decision — approve or decline, once; the
   * approving link can withdraw that approval at any time.
   */
  decideParentConsent: (token: string, decision: ConsentDecision) =>
    apiFetch<ParentConsentLink>("/v1/parent-consent/decision", {
      method: "POST",
      json: { token, decision },
    }),
};
