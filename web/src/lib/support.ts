// The one support destination of every Apparule product (web, app, store listings), the public deletion page and the child safety standards.
import { OPEN_SOURCE_URL, absoluteUrl } from "@/lib/site";

export const SUPPORT_PATH = "/support";
// The address the mobile app and both store listings give: the one live host.
export const APP_SUPPORT_URL = `${OPEN_SOURCE_URL}${SUPPORT_PATH}`;
export const DELETE_ACCOUNT_PATH = "/delete-account";
// The deletion page the app's Delete Account screen opens, on the one live host.
export const APP_DELETE_ACCOUNT_URL = `${OPEN_SOURCE_URL}${DELETE_ACCOUNT_PATH}`;
export const DELETE_ACCOUNT_SCREEN = "/dashboard/settings/account/delete";
// The child safety standards page the Google Play child safety form links to.
export const CHILD_SAFETY_PATH = "/child-safety";

// The Apparule Terms' contact line (terms.cuesoft.io/apparule/#contact).
export const SUPPORT_EMAIL = "hello@cuesoft.io";
export const SUPPORT_PHONES = ["+1 302 670 7551", "+234 915 880 1821"] as const;

export const HELP_CENTRE_URL = "https://cuesoft.gitbook.io/apparule";
export const PRIVACY_NOTICE_URL = "https://privacy.cuesoft.io/apparule/";
export const TERMS_URL = "https://terms.cuesoft.io/apparule/";
// The privacy notice's section on under 18s and their parents or guardians.
export const PARENT_CONSENT_URL = `${PRIVACY_NOTICE_URL}#under-18s-and-parents-or-guardians`;

/** The support page's address on this deployment, for llms.txt and the sitemap. */
export function supportUrl(): string {
  return absoluteUrl(SUPPORT_PATH);
}

/** `tel:` target of a printed phone number. */
export function telHref(phone: string): string {
  return `tel:${phone.replace(/[^+\d]/g, "")}`;
}
