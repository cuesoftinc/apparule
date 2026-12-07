/**
 * The caller's address for api/common. The /api/v1 proxy reaches common
 * through this server's own egress, so common's X-Forwarded-For names the
 * server, not the person; the proxy therefore sends the address it read,
 * signed with the secret it shares with common, in X-Apparule-Client:
 * "<ip>;<unix seconds>;<hex HMAC-SHA256 of "<ip>;<unix seconds>">".
 * Common believes only a valid, fresh signature, so a direct caller cannot
 * write one. Server-side only.
 */

import { createHash, createHmac, timingSafeEqual } from "node:crypto";
import { isIP } from "node:net";

export const CLIENT_ADDRESS_HEADER = "x-apparule-client";

/** The secret header Cloudflare's edge rule stamps (cuesoft-iac, originProof); a browser's own copy is never believed. */
export const ORIGIN_PROOF_HEADER = "x-origin-proof";

/** The visitor's address as Cloudflare resolved it; believed only on a request that proves it came through Cloudflare. */
export const CLOUDFLARE_VISITOR_HEADER = "cf-connecting-ip";

/**
 * The address Firebase App Hosting puts on every request: the peer its front
 * end saw. The platform sets it over any value a caller sends: on 7 Dec 2026 a
 * request with x-fah-client-ip 198.51.100.77 reached the staging backend through
 * the hosted.app address and through apparule.cuesoft.io, and this server logged
 * the caller's real address and Cloudflare's edge address, never the forged one;
 * a forged X-Forwarded-For prefix left the platform-added right-hand entries
 * unchanged too. Undocumented, so a change in the platform's behaviour is the
 * one thing this relies on.
 */
export const PLATFORM_ADDRESS_HEADER = "x-fah-client-ip";

export type HeaderReader = { get(name: string): string | null };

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

const ipv4ToNumber = (ip: string): number =>
  ip.split(".").reduce((n, part) => n * 256 + Number(part), 0);

const inIpv4Range = (ip: string, base: string, bits: number): boolean => {
  const size = 2 ** (32 - bits);
  return (
    Math.floor(ipv4ToNumber(ip) / size) ===
    Math.floor(ipv4ToNumber(base) / size)
  );
};

/** Addresses no person browses from: they name an internal hop. */
const INTERNAL_IPV4: ReadonlyArray<readonly [string, number]> = [
  ["0.0.0.0", 8],
  ["10.0.0.0", 8],
  ["100.64.0.0", 10],
  ["127.0.0.0", 8],
  ["169.254.0.0", 16],
  ["172.16.0.0", 12],
  ["192.168.0.0", 16],
];

/** Google's documented load balancer proxy and health check ranges. */
const GOOGLE_FRONT_END_IPV4: ReadonlyArray<readonly [string, number]> = [
  ["130.211.0.0", 22],
  ["35.191.0.0", 16],
];

/**
 * Why the address read at TRUSTED_PROXY_HOPS cannot be a person, or null when
 * nothing says so: it is an internal or Google front-end address, or it is
 * neither x-fah-client-ip, the address Firebase App Hosting puts on every
 * request (undocumented, so only compared, never used), nor the address that
 * a proxy appended after it (appendedBy: behind Cloudflare the platform sees
 * Cloudflare's address, and the visitor is the entry just before it). A hop
 * count that is too low reads the proxy's own address; one that is too high
 * reads a value the caller wrote. Only the first shows here, and only for
 * these addresses.
 */
export const suspectCallerAddress = (
  ip: string,
  platformAddress: string | null = null,
  appendedBy: string | null = null,
): string | null => {
  const v4 = ip.toLowerCase().replace(/^::ffff:/, "");
  if (isIP(v4) === 4) {
    if (INTERNAL_IPV4.some(([base, bits]) => inIpv4Range(v4, base, bits)))
      return `${ip} is an internal address`;
    if (
      GOOGLE_FRONT_END_IPV4.some(([base, bits]) => inIpv4Range(v4, base, bits))
    )
      return `${ip} is a Google front end`;
  } else if (/^(::1?|f[cd][0-9a-f]{2}:|fe[89ab][0-9a-f]:)/.test(v4)) {
    return `${ip} is an internal address`;
  }
  const platform = platformAddress?.trim().toLowerCase();
  if (
    platform &&
    isIP(platform) &&
    platform !== ip.toLowerCase() &&
    platform !== appendedBy?.trim().toLowerCase()
  )
    return `the platform says the caller is ${platform}, not ${ip}`;
  return null;
};

const SUSPECT_LOG_GAP_MS = 60_000;
let lastSuspectLog = 0;

/** Logs a suspect address at most once a minute, so a flood cannot fill the log. */
export const warnSuspectCallerAddress = (
  reason: string,
  hops: number,
  now: number = Date.now(),
): boolean => {
  if (now - lastSuspectLog < SUSPECT_LOG_GAP_MS) return false;
  lastSuspectLog = now;
  console.error(
    `caller address read with TRUSTED_PROXY_HOPS=${hops} looks wrong (${reason}); every caller may be counted as one source until the hop count is corrected`,
  );
  return true;
};

export const signClientAddress = (
  secret: string,
  ip: string,
  now: Date = new Date(),
): string => {
  const payload = `${ip};${Math.floor(now.getTime() / 1000)}`;
  return `${payload};${createHmac("sha256", secret).update(payload).digest("hex")}`;
};

const sha256 = (value: string): Buffer =>
  createHash("sha256").update(value).digest();

/** Whether the request carries the edge's secret: false with no secret set, so nothing is proven by default. */
export const originProven = (
  headers: HeaderReader,
  originProofSecret: string,
): boolean => {
  const provided = headers.get(ORIGIN_PROOF_HEADER);
  if (!originProofSecret || !provided) return false;
  return timingSafeEqual(sha256(provided), sha256(originProofSecret));
};

const validAddress = (value: string | null | undefined): string | null => {
  const ip = value?.trim();
  return ip && isIP(ip) ? ip : null;
};

/**
 * The address to count a request against. Forwarded addresses are believed
 * only on a request that proves it came through Cloudflare (the stamped
 * ORIGIN_PROOF header): then it is Cloudflare's CF-Connecting-IP, or, without
 * that header, the entry TRUSTED_PROXY_HOPS from the right of X-Forwarded-For.
 * Any other request (the backend's hosted.app address, the load balancer, a
 * deploy before the secret is set) is counted by x-fah-client-ip, the peer the
 * platform saw, and every X-Forwarded-For entry and CF-Connecting-IP it sent
 * is ignored, so a caller cannot choose the source it is counted under.
 */
export const visitorAddress = (
  headers: HeaderReader,
  hops: number,
  originProofSecret: string,
): string | null => {
  const platformAddress = validAddress(headers.get(PLATFORM_ADDRESS_HEADER));
  if (!originProven(headers, originProofSecret)) return platformAddress;
  const cloudflare = validAddress(headers.get(CLOUDFLARE_VISITOR_HEADER));
  if (cloudflare) return cloudflare;
  const forwardedFor = headers.get("x-forwarded-for");
  const ip = callerAddress(forwardedFor, hops);
  if (!ip) return platformAddress;
  const parts = (forwardedFor ?? "").split(",");
  const appendedBy = hops > 1 ? parts[parts.length - hops + 1] : null;
  const suspect = suspectCallerAddress(ip, platformAddress, appendedBy);
  if (suspect) warnSuspectCallerAddress(suspect, hops);
  return ip;
};

/**
 * The header value to send, or null when the address cannot be vouched for. An
 * address that looks like a hop and not a person (see suspectCallerAddress) is
 * logged and still sent: the count is wrong, but refusing the call is worse.
 */
export const clientAddressHeader = (
  headers: HeaderReader,
  hops: number,
  secret: string,
  originProofSecret: string,
): string | null => {
  if (!secret) return null;
  const ip = visitorAddress(headers, hops, originProofSecret);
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
