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
