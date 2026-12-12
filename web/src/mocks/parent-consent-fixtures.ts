// The parent_consent GET /me sends for each state, built as the API builds
// it (api/common/internal/repository/accounts.go parentConsentOf): only a
// link no parent answered (open, expired or replaced) carries expires_at;
// once a parent approved or declined there is none, so Parent Approval reads
// "Sent <date>". A forgotten address (30 days after its link closed) is
// null. Tests and the TEST_MODE hold states use this, never a hand-built one.
import type { ParentConsent } from "@/models";

export type ParentConsentFixture =
  "waiting" | "declined" | "asked-again" | "expired" | "forgotten" | "approved";

export const PARENT_CONSENT_FIXTURES: readonly ParentConsentFixture[] = [
  "waiting",
  "declined",
  "asked-again",
  "expired",
  "forgotten",
  "approved",
];

const DAY = 86_400_000;

export function parentConsentAs(
  kind: ParentConsentFixture,
  {
    email = "mum@example.com",
    name = "Ngozi Adeyemi",
    sentAt = "2026-12-07T10:00:00Z",
  }: { email?: string; name?: string; sentAt?: string } = {},
): ParentConsent {
  const expires = new Date(Date.parse(sentAt) + 7 * DAY).toISOString();
  const base = {
    parent_email: email,
    parent_name: name,
    sent_at: sentAt,
    declined_by: null,
  };
  switch (kind) {
    case "waiting":
      return { ...base, state: "pending", expires_at: expires, expired: false };
    case "declined":
      // The newest link is the one the parent declined.
      return {
        ...base,
        state: "declined",
        expires_at: null,
        expired: false,
        declined_by: email,
      };
    case "asked-again":
      // A new link to the parent who declined, not answered yet.
      return {
        ...base,
        state: "pending",
        expires_at: expires,
        expired: false,
        declined_by: email,
      };
    case "expired":
      return { ...base, state: "pending", expires_at: expires, expired: true };
    case "forgotten":
      return {
        ...base,
        state: "pending",
        parent_email: null,
        parent_name: null,
        expires_at: expires,
        expired: true,
      };
    case "approved":
      return { ...base, state: "approved", expires_at: null, expired: false };
  }
}
