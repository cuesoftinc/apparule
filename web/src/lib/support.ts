// The one support destination of every Apparule product (web, app, store listings), the public deletion page and the child safety standards.
import { COMMERCIAL_URL, absoluteUrl } from "@/lib/site";

/** The sign-in screen, the way into the app from every public page. */
export const SIGN_IN_PATH = "/signin";
export const SUPPORT_PATH = "/support";
// The address the mobile app and both store listings give: the production host.
export const APP_SUPPORT_URL = `${COMMERCIAL_URL}${SUPPORT_PATH}`;
export const DELETE_ACCOUNT_PATH = "/delete-account";
// The deletion page the app's Delete Account screen opens, on the production host.
export const APP_DELETE_ACCOUNT_URL = `${COMMERCIAL_URL}${DELETE_ACCOUNT_PATH}`;
export const DELETE_ACCOUNT_SCREEN = "/dashboard/settings/account/delete";
// The child safety standards page the Google Play child safety form links to.
export const CHILD_SAFETY_PATH = "/child-safety";

// The Apparule Terms' contact line (terms.cuesoft.io/apparule/#contact).
export const SUPPORT_EMAIL = "hello@cuesoft.io";
export const SUPPORT_PHONES = ["+1 302 670 7551", "+234 915 880 1821"] as const;
/** The region each printed number belongs to, so two Call Us rows read apart. */
export const SUPPORT_PHONE_REGIONS: Record<
  (typeof SUPPORT_PHONES)[number],
  string
> = {
  "+1 302 670 7551": "US",
  "+234 915 880 1821": "NG",
};

// The privacy section: what Apparule collects, who sees a snapshot, the 30-day photo retention and the rights links.
export const PRIVACY_PATH = "/privacy";

export const HELP_CENTRE_URL = "https://cuesoft.gitbook.io/apparule";
export const PRIVACY_NOTICE_URL = "https://privacy.cuesoft.io/apparule/";
export const TERMS_URL = "https://terms.cuesoft.io/apparule/";
/** A section of the full notice, by its heading's anchor. */
export const privacyNoticeSection = (anchor: string) =>
  `${PRIVACY_NOTICE_URL}#${anchor}`;

/** The support page's address on this deployment, for llms.txt and the sitemap. */
export function supportUrl(): string {
  return absoluteUrl(SUPPORT_PATH);
}

/** `tel:` target of a printed phone number. */
export function telHref(phone: string): string {
  return `tel:${phone.replace(/[^+\d]/g, "")}`;
}
