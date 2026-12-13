// The words a 13 to 17 account's parent approval shows on the web, shared by
// Settings and the age step so both say the same thing.
import type { ParentConsent } from "@/models";
import { N_ } from "@/i18n/marker";
import { pickLocale } from "@/i18n/active";
import { tNow } from "@/i18n/marker";

export const PARENT_APPROVAL = N_("Parent Approval");

/** The address is locked once a parent declined. */
export const DECLINED_ONLY = N_(
  "Only the parent or guardian who declined can be asked again. To ask someone else, contact support.",
);

/** A day as the email writes it: 13 December 2026. */
export function consentDate(iso: string): string {
  return new Intl.DateTimeFormat(pickLocale("en-GB"), {
    day: "numeric",
    month: "long",
    year: "numeric",
    timeZone: "UTC",
  }).format(new Date(iso));
}

/** The Settings value for where the approval stands. */
export function parentConsentLabel(consent: ParentConsent): string {
  if (consent.state === "approved") return tNow("Approved");
  if (consent.state === "declined") return tNow("Declined");
  return consent.expired ? tNow("Link Expired") : tNow("Waiting");
}

/** Whether the account still waits for a parent or guardian: held, it sees only Parent Approval. */
export function waitingForParent(consent: ParentConsent | null | undefined) {
  return Boolean(consent && consent.state !== "approved");
}

/** The banner copy and tone for where the approval stands. */
export function parentConsentBanner(consent: ParentConsent): {
  tone: "info" | "warn" | "success";
  message: string;
} {
  if (consent.state === "approved") {
    return {
      tone: "success",
      message: N_("Your parent or guardian approved your account."),
    };
  }
  if (consent.state === "declined") {
    return {
      tone: "warn",
      message: N_(
        "Your parent or guardian declined your account. You can ask them again.",
      ),
    };
  }
  if (consent.expired) {
    return {
      tone: "warn",
      message: N_(
        "The link we emailed your parent or guardian expired. Send them a new one.",
      ),
    };
  }
  if (!consent.sent_at) {
    return {
      tone: "warn",
      message: N_(
        "We have not emailed your parent or guardian yet. Send them a link to approve your account.",
      ),
    };
  }
  return {
    tone: "info",
    message: N_(
      "Your parent or guardian has not approved your account yet. You can use Apparule once they do.",
    ),
  };
}
