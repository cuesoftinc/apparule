// The words a 13 to 17 account's parent approval shows on the web, shared by
// Settings and the age step so both say the same thing.
import type { ParentConsent } from "@/models";

export const PARENT_APPROVAL = "Parent Approval";

/** The Settings value for where the approval stands. */
export function parentConsentLabel(consent: ParentConsent): string {
  if (consent.state === "approved") return "Approved";
  if (consent.state === "declined") return "Declined";
  return consent.expired ? "Link Expired" : "Waiting";
}

/** Whether the account still waits for a parent or guardian. */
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
      message: "Your parent or guardian approved your account.",
    };
  }
  if (consent.state === "declined") {
    return {
      tone: "warn",
      message:
        "Your parent or guardian declined your account. You can still look around, or ask them again.",
    };
  }
  if (consent.expired) {
    return {
      tone: "warn",
      message:
        "The link we emailed your parent or guardian expired. Send them a new one.",
    };
  }
  if (!consent.sent_at) {
    return {
      tone: "warn",
      message:
        "We have not emailed your parent or guardian yet. Send them a link to approve your account.",
    };
  }
  return {
    tone: "info",
    message:
      "Your parent or guardian has not approved your account yet. Until they do, you can look around but cannot post, message, measure or order.",
  };
}
