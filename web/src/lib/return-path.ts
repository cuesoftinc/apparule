// Where sign-in returns to: a path on this site, carried as /signin?redirectTo=
// and, across the Google or Apple round trip, in this tab's session storage.
// Anything that does not resolve to a path on this site (another origin, a
// protocol-relative or backslash form, the sign-in screens themselves) falls
// back to the dashboard.

export const DEFAULT_RETURN_PATH = "/dashboard";
const STORAGE_KEY = "apparule_return_to";
const BASE = "https://apparule.invalid";

/** The path to land on after signing in, or the dashboard when the value is not a same-site path. */
export function safeReturnPath(raw: unknown): string {
  if (typeof raw !== "string" || !raw.startsWith("/")) {
    return DEFAULT_RETURN_PATH;
  }
  let url: URL;
  try {
    url = new URL(raw, BASE);
  } catch {
    return DEFAULT_RETURN_PATH;
  }
  // "//host" and "/\host" resolve to another origin and are refused here.
  if (url.origin !== BASE) return DEFAULT_RETURN_PATH;
  if (/^\/(signin|auth)(\/|$)/.test(url.pathname)) return DEFAULT_RETURN_PATH;
  return `${url.pathname}${url.search}${url.hash}`;
}

/** Keep the return path for a sign-in that leaves the site (Google, Apple). */
export function rememberReturnPath(path: string): void {
  try {
    window.sessionStorage.setItem(STORAGE_KEY, safeReturnPath(path));
  } catch {
    // Storage off: the callback lands on the dashboard.
  }
}

/** The return path a Google or Apple sign-in left, validated again. */
export function readReturnPath(): string {
  try {
    return safeReturnPath(window.sessionStorage.getItem(STORAGE_KEY));
  } catch {
    return DEFAULT_RETURN_PATH;
  }
}

/** Forget the return path once sign-in has landed. */
export function clearReturnPath(): void {
  try {
    window.sessionStorage.removeItem(STORAGE_KEY);
  } catch {
    // Nothing kept.
  }
}
