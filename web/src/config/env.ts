// Typed access to environment switches (web standard: env access goes
// through this module only). NEXT_PUBLIC_* values are inlined at build time.
//
// NEXT_PUBLIC_TEST_MODE=true puts the app in TEST_MODE: GoogleAuthButton
// navigates straight to the dashboard (no Google redirect) and the API client
// targets the in-app mock server (/api/mock/v1).
//
// Otherwise the app runs against the real backend (system-design.md §7):
// Google sign-in through the API's SSO flow (X-1) and /api/v1, which the server-side proxy
// (src/app/api/v1) forwards to api/common, and /api/v1/uploads to
// api/uploads. The API URLs are read at request time on the server, so
// one image runs anywhere.
const testMode = process.env.NEXT_PUBLIC_TEST_MODE === "true";

export const env = {
  /**
   * Cloudflare Turnstile site key (public). Set, the email code form runs the
   * human check and sends its token; unset, it shows none and the API decides
   * (TURNSTILE_MODE). Never set in TEST_MODE.
   */
  turnstileSiteKey: testMode
    ? ""
    : (process.env.NEXT_PUBLIC_TURNSTILE_SITE_KEY ?? "").trim(),
  /**
   * TEST_MODE (web-standard): NEXT_PUBLIC_TEST_MODE=true →
   * - GoogleAuthButton navigates straight to /dashboard (no Google redirect), and
   * - the API client targets the in-app mock server (/api/mock).
   */
  testMode,
  /** Sockets run against the real backend only: never in TEST_MODE or under the test runner. */
  realtime: !testMode && process.env.NODE_ENV !== "test",
} as const;

// A production server listens on 8080 itself, so a localhost default there loops back into this proxy.
const localDefault = (url: string) =>
  process.env.NODE_ENV === "production" ? undefined : url;

/**
 * Server-only: where the /api/v1 proxy forwards. Read per request so the
 * same build serves compose (http://common:8080) and cloud.
 */
export const serverEnv = () => ({
  apiUrl: process.env.API_URL ?? localDefault("http://localhost:8080"),
  uploadsUrl: process.env.UPLOADS_URL ?? localDefault("http://localhost:8082"),
  /**
   * How many proxies sit in front of this server: on a stamped request without
   * CF-Connecting-IP the visitor is that many entries from the right of
   * X-Forwarded-For, believed only when the entry after it is the platform's
   * own. 0 (unset) stops the start on Cloud Run.
   */
  trustedProxyHops:
    Number.parseInt(process.env.TRUSTED_PROXY_HOPS ?? "", 10) || 0,
  /**
   * The secret header value Cloudflare's edge rule stamps (X-Origin-Proof,
   * cuesoft-iac originProof). Only a request carrying it is believed about
   * the visitor's address; without it a request is counted by the address the
   * platform saw, and one from a Cloudflare edge is not vouched for at all.
   */
  originProofSecret: process.env.ORIGIN_PROOF_SECRET?.trim() ?? "",
  /** Optional: the value before a rotation, accepted too while the edge changes over; unset or empty is never accepted. */
  originProofSecretPrevious:
    process.env.ORIGIN_PROOF_SECRET_PREVIOUS?.trim() ?? "",
  /** Shared with api/common (CLIENT_ADDRESS_SECRET): signs the address forwarded. */
  clientAddressSecret: process.env.CLIENT_ADDRESS_SECRET?.trim() ?? "",
});

/** Shortest CLIENT_ADDRESS_SECRET common accepts on Cloud Run. */
const MIN_CLIENT_ADDRESS_SECRET = 32;

/**
 * What is wrong with the settings that let common tell web callers apart; the
 * web half of what common requires on Cloud Run.
 */
export const addressSigningProblems = (
  settings: ReturnType<typeof serverEnv> = serverEnv(),
): string[] => {
  const problems: string[] = [];
  if (settings.trustedProxyHops < 1)
    problems.push(
      "TRUSTED_PROXY_HOPS is unset or 0: a stamped request without CF-Connecting-IP cannot be read, so it shares this server's one sign-in source",
    );
  if (settings.clientAddressSecret.length < MIN_CLIENT_ADDRESS_SECRET)
    problems.push(
      `CLIENT_ADDRESS_SECRET is unset or shorter than ${MIN_CLIENT_ADDRESS_SECRET} characters: the address is not forwarded, so every web caller shares one sign-in source`,
    );
  return problems;
};
