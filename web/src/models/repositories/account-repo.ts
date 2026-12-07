// Account + consent repository — api.md §2 (auth & consent group) plus the
// B7 Account & data rights endpoints (export / delete-all).
import { apiFetch } from "@/lib/api";
import type {
  Account,
  ConsentRecord,
  NotificationPrefs,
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
  /** A-10 one-time chooser / settings edit — persists the manual field set. */
  measurement_template?: MeasurementTemplate;
}

export const accountRepo = {
  /** GET /api/v1/me — idempotent upsert on first login (flows/auth.md §3). */
  me: () => apiFetch<Account>("/v1/me"),

  /** PATCH /api/v1/me — username claim/rename (1x/30d) → 409 name_taken. */
  updateMe: (patch: AccountPatch) =>
    apiFetch<Account>("/v1/me", { method: "PATCH", json: patch }),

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
    apiFetch<Account>("/v1/me/deletion", { method: "POST" }),

  /**
   * PUT /api/v1/me/age-band — the age step. 13 to 17 sends the parent or
   * guardian's address, which the API emails a link to approve the account.
   */
  setAgeBand: (band: "13_17" | "18_plus", parentEmail?: string) =>
    apiFetch<Account>("/v1/me/age-band", {
      method: "PUT",
      json:
        band === "13_17"
          ? { band, parent_consent: true, parent_email: parentEmail }
          : { band },
    }),

  /** POST /api/v1/me/parent-consent — a new link that replaces the old. */
  sendParentConsent: (parentEmail: string) =>
    apiFetch<Account>("/v1/me/parent-consent", {
      method: "POST",
      json: { parent_email: parentEmail },
    }),

  /** GET /api/v1/parent-consent/{token} — the parent's page; no session. */
  parentConsentLink: (token: string) =>
    apiFetch<ParentConsentLink>(
      `/v1/parent-consent/${encodeURIComponent(token)}`,
    ),

  /** POST /api/v1/parent-consent/{token} — approve or decline, once. */
  decideParentConsent: (token: string, decision: "approve" | "decline") =>
    apiFetch<ParentConsentLink>(
      `/v1/parent-consent/${encodeURIComponent(token)}`,
      { method: "POST", json: { decision } },
    ),
};
