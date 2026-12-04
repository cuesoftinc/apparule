/**
 * The caller's address for api/common. The /api/v1 proxy reaches common
 * through this server's own egress, so common's X-Forwarded-For names the
 * server, not the person; the proxy therefore sends the address it read,
 * signed with the secret it shares with common, in X-Apparule-Client:
 * "<ip>;<unix seconds>;<hex HMAC-SHA256 of "<ip>;<unix seconds>">".
 * Common believes only a valid, fresh signature, so a direct caller cannot
 * write one. Server-side only.
 */

import { createHmac } from "node:crypto";
import { isIP } from "node:net";

export const CLIENT_ADDRESS_HEADER = "x-apparule-client";

/** The address TRUSTED_PROXY_HOPS entries from the right of X-Forwarded-For. */
export const callerAddress = (
  forwardedFor: string | null,
  hops: number,
): string | null => {
  if (hops < 1 || !forwardedFor) return null;
  const parts = forwardedFor.split(",");
  if (parts.length < hops) return null;
  const ip = parts[parts.length - hops].trim();
  return isIP(ip) ? ip : null;
};

export const signClientAddress = (
  secret: string,
  ip: string,
  now: Date = new Date(),
): string => {
  const payload = `${ip};${Math.floor(now.getTime() / 1000)}`;
  return `${payload};${createHmac("sha256", secret).update(payload).digest("hex")}`;
};

/** The header value to send, or null when the address cannot be vouched for. */
export const clientAddressHeader = (
  forwardedFor: string | null,
  hops: number,
  secret: string,
): string | null => {
  if (!secret) return null;
  const ip = callerAddress(forwardedFor, hops);
  return ip ? signClientAddress(secret, ip) : null;
};

/** An address no person has (RFC 5737 documentation range), signed for the start-up check. */
export const PROBE_ADDRESS = "192.0.2.1";

/** What common says of a signature made with this server's secret. */
export type SigningCheck = "verified" | "rejected" | "unknown";

/**
 * Asks common whether it accepts a value signed with this server's secret, so
 * a secret that differs from common's is caught at start. Only an answer from
 * common that says no is "rejected"; an unreachable common, or one that does
 * not have the route yet (an older release), is "unknown" and not a reason to
 * stop, since common and the web app release on their own.
 */
export const checkSigningWithCommon = async (
  apiUrl: string | undefined,
  secret: string,
  {
    fetchImpl = fetch,
    attempts = 2,
    gapMs = 1000,
    timeoutMs = 3000,
  }: {
    fetchImpl?: typeof fetch;
    attempts?: number;
    gapMs?: number;
    timeoutMs?: number;
  } = {},
): Promise<SigningCheck> => {
  if (!apiUrl) return "unknown";
  for (let attempt = 0; attempt < attempts; attempt++) {
    if (attempt > 0) await new Promise((resolve) => setTimeout(resolve, gapMs));
    try {
      const response = await fetchImpl(`${apiUrl}/api/v1/auth/client-address`, {
        headers: {
          [CLIENT_ADDRESS_HEADER]: signClientAddress(secret, PROBE_ADDRESS),
        },
        cache: "no-store",
        signal: AbortSignal.timeout(timeoutMs),
      });
      if (response.status === 404) return "unknown";
      if (!response.ok) continue;
      const body: unknown = await response.json();
      const verified = (body as { verified?: unknown } | null)?.verified;
      if (typeof verified === "boolean")
        return verified ? "verified" : "rejected";
    } catch {
      // Unreachable or not JSON: try again, then say unknown.
    }
  }
  return "unknown";
};
