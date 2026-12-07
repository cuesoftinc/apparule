// Account + consent repository — api.md §2 (auth & consent group) plus the
// B7 Account & data rights endpoints (export / delete-all).
import { apiFetch } from "@/lib/api";
import type {
  Account,
  ConsentRecord,
  NotificationPrefs,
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
  /** A-10 one-time chooser / settings edit — persists the manual field set. */
  measurement_template?: MeasurementTemplate;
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
  model_training: false,
  share_links: false,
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

  /** PATCH /api/v1/me — username claim/rename (1x/30d) → 409 name_taken. */
  updateMe: (patch: AccountPatch) =>
    apiFetch<Account>("/v1/me", { method: "PATCH", json: patch }).then(
      withPrefDefaults,
    ),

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
};
