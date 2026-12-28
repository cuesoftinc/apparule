// A server-side read of api/common as a visitor with no session, for the link
// previews of the public pages (/p/{id}, /u/{username}), and whether such an
// address names anything at all, so an unknown one is a real 404. Runs in the
// Next server, never the browser.
import { cache } from "react";
import { env, serverEnv } from "@/config/env";
import {
  CLIENT_ADDRESS_HEADER,
  clientAddressHeader,
} from "@/lib/client-address";

/** The request headers the caller's address is read from. */
export interface CallerHeaders {
  get(name: string): string | null;
}

const TIMEOUT_MS = 4000;

/** Where `/v1{path}` is read: the API, or the in-app mock in TEST_MODE. */
function visitorUrl(path: string, caller: CallerHeaders): string | null {
  if (env.testMode) {
    const host = caller.get("host");
    if (!host) return null;
    const proto = caller.get("x-forwarded-proto") ?? "http";
    return `${proto}://${host}/api/mock/v1${path}`;
  }
  const { apiUrl } = serverEnv();
  return apiUrl ? `${apiUrl}/api/v1${path}` : null;
}

interface Answer {
  /** The HTTP status; 0 when no answer came (no API, a timeout, a dropped connection). */
  status: number;
  body: unknown;
}

/**
 * One GET, shared by everything that reads the same address while one page is
 * drawn (generateMetadata and the page itself): anonymous reads are counted
 * per caller address, so a page never spends two on one answer.
 */
const getOnce = cache(async (url: string, headers: string): Promise<Answer> => {
  try {
    const res = await fetch(url, {
      headers: JSON.parse(headers) as Record<string, string>,
      cache: "no-store",
      signal: AbortSignal.timeout(TIMEOUT_MS),
    });
    return { status: res.status, body: res.ok ? await res.json() : null };
  } catch {
    return { status: 0, body: null };
  }
});

/** GET /v1{path} as a reader with no session or, with `session`, as the caller (their cookie). */
async function read(
  path: string,
  caller: CallerHeaders,
  session = false,
): Promise<Answer> {
  const url = visitorUrl(path, caller);
  if (!url) return { status: 0, body: null };
  const {
    trustedProxyHops,
    clientAddressSecret,
    originProofSecret,
    originProofSecretPrevious,
  } = serverEnv();
  // Common counts anonymous reads per caller address; without the signed
  // address every link preview would share this server's one allowance.
  const address = env.testMode
    ? null
    : clientAddressHeader(
        caller,
        trustedProxyHops,
        clientAddressSecret,
        originProofSecret,
        originProofSecretPrevious,
      );
  const headers: Record<string, string> = address
    ? { [CLIENT_ADDRESS_HEADER]: address }
    : {};
  if (session) {
    headers.cookie = caller.get("cookie") ?? "";
    const site = forwardedSite(caller);
    if (site) headers["sec-fetch-site"] = site;
  }
  return getOnce(url, JSON.stringify(headers));
}

/**
 * The Fetch Metadata the caller's own read carries, or null when the page was
 * opened from another site and must not read as the caller at all: a page that
 * links to or frames /u/{name} would otherwise learn from 404 or 200 whether
 * its visitor may see a private or blocked item (an XS-Leak).
 *
 * - same-origin is forwarded as sent.
 * - none (typed, a bookmark: the person, not a page, opened it) reads as
 *   same-origin, since no other site can start such a navigation.
 * - no header (an old browser, a crawler) is forwarded as none at all, so the
 *   API's own cookie check (CookieRequestAllowed) decides.
 * - same-site and cross-site read anonymously only.
 */
function forwardedSite(caller: CallerHeaders): string | null | undefined {
  const site = caller.get("sec-fetch-site")?.trim().toLowerCase();
  if (!site) return undefined;
  if (site === "same-origin" || site === "none") return "same-origin";
  return null;
}

/** GET /v1{path} as a reader with no session; null for anything but a 200. */
export async function readAsVisitor<T>(
  path: string,
  caller: CallerHeaders,
): Promise<T | null> {
  const answer = await read(path, caller);
  return answer.status === 200 ? (answer.body as T) : null;
}

/**
 * Whether /v1{path} names nothing this caller may read: a 404 to a visitor
 * and, when the caller carries a cookie (a signed-in owner may read what a
 * stranger may not), a 404 to them too, unless another site opened the page
 * (forwardedSite). Anything but a 404 (a timeout, 429,
 * 5xx) is not missing: the page draws and says what it can.
 */
export async function missingFor(
  path: string,
  caller: CallerHeaders,
): Promise<boolean> {
  if ((await read(path, caller)).status !== 404) return false;
  if (!caller.get("cookie") || forwardedSite(caller) === null) return true;
  return (await read(path, caller, true)).status === 404;
}
