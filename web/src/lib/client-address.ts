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
import { BlockList, isIP } from "node:net";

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

/** Cloudflare's published edge ranges (https://www.cloudflare.com/ips-v4 and /ips-v6, read 7 Dec 2026). */
export const CLOUDFLARE_RANGES: ReadonlyArray<string> = [
  "173.245.48.0/20",
  "103.21.244.0/22",
  "103.22.200.0/22",
  "103.31.4.0/22",
  "141.101.64.0/18",
  "108.162.192.0/18",
  "190.93.240.0/20",
  "188.114.96.0/20",
  "197.234.240.0/22",
  "198.41.128.0/17",
  "162.158.0.0/15",
  "104.16.0.0/13",
  "104.24.0.0/14",
  "172.64.0.0/13",
  "131.0.72.0/22",
  "2400:cb00::/32",
  "2606:4700::/32",
  "2803:f800::/32",
  "2405:b500::/32",
  "2405:8100::/32",
  "2a06:98c0::/29",
  "2c0f:f248::/32",
];

const validAddress = (value: string | null | undefined): string | null => {
  const ip = value?.trim();
  return ip && isIP(ip) ? ip : null;
};

const blockList = (ranges: ReadonlyArray<string>): BlockList => {
  const list = new BlockList();
  for (const range of ranges) {
    const [base, bits] = range.split("/");
    list.addSubnet(base, Number(bits), isIP(base) === 6 ? "ipv6" : "ipv4");
  }
  return list;
};

/** Whether an address is in a list (an IPv4-mapped IPv6 form counts as its IPv4 address). */
const inList = (list: BlockList, value: string): boolean => {
  const ip = value
    .trim()
    .toLowerCase()
    .replace(/^::ffff:(?=\d+\.\d+\.\d+\.\d+$)/, "");
  const family = isIP(ip);
  if (family === 0) return false;
  return list.check(ip, family === 6 ? "ipv6" : "ipv4");
};

const cloudflareRanges = blockList(CLOUDFLARE_RANGES);

/** Whether an address is one of Cloudflare's edges (an IPv4-mapped IPv6 form counts as its IPv4 address). */
export const isCloudflareAddress = (value: string): boolean =>
  inList(cloudflareRanges, value);

/** Addresses no person browses from: they name an internal hop. */
export const INTERNAL_RANGES: ReadonlyArray<string> = [
  "0.0.0.0/8",
  "10.0.0.0/8",
  "100.64.0.0/10",
  "127.0.0.0/8",
  "169.254.0.0/16",
  "172.16.0.0/12",
  "192.168.0.0/16",
  "::/127",
  "fc00::/7",
  "fe80::/10",
];

/** Google's documented load balancer proxy and health check ranges. */
export const GOOGLE_FRONT_END_RANGES: ReadonlyArray<string> = [
  "130.211.0.0/22",
  "35.191.0.0/16",
];

const internalRanges = blockList(INTERNAL_RANGES);
const googleFrontEndRanges = blockList(GOOGLE_FRONT_END_RANGES);

/**
 * What an address is when it names a shared hop and not a person (internal, or
 * one of Google's front ends), or null. Such an address would stand for every
 * caller behind that hop: x-fah-client-ip naming the platform's own hop instead
 * of the peer (it is undocumented), or a hop count read from the wrong entry.
 */
export const sharedHopKind = (ip: string): string | null => {
  if (inList(internalRanges, ip)) return "an internal address";
  if (inList(googleFrontEndRanges, ip)) return "a Google front end";
  return null;
};

/**
 * How many X-Forwarded-For entries App Hosting itself appends on the right: its
 * load balancer (a 35.219.200.x address on staging, outside the documented
 * front-end ranges) and Cloud Run's own peer, read on staging 7 Dec 2026. A
 * caller writes only entries to the left of them.
 */
export const PLATFORM_APPENDED_ENTRIES = 2;

/** Which of the platform's own X-Forwarded-For entries an address is, or null when it is none of them. */
export const platformHopKind = (
  ip: string,
  forwardedFor: string | null,
): string | null => {
  if (!forwardedFor) return null;
  const parts = forwardedFor
    .split(",")
    .map((part) => part.trim().toLowerCase());
  const fromRight = parts.length - parts.lastIndexOf(ip.trim().toLowerCase());
  return fromRight <= PLATFORM_APPENDED_ENTRIES
    ? `the platform's own hop, X-Forwarded-For entry ${fromRight} from the right`
    : null;
};

/**
 * The visitor on a stamped request that has no CF-Connecting-IP: the entry
 * TRUSTED_PROXY_HOPS from the right of X-Forwarded-For, believed only when the
 * entry after it is the platform's own, the last one equal to x-fah-client-ip.
 * Behind Cloudflare the edge appends the visitor and App Hosting's load
 * balancer then appends the edge it saw, so every entry a caller wrote sits to
 * the left of both: neither those entries nor a wrong hop count can name the
 * visitor, and either gives null.
 */
export const edgeAppendedAddress = (
  forwardedFor: string | null,
  hops: number,
  platformAddress: string | null,
): string | null => {
  if (!forwardedFor || !platformAddress || hops < 2) return null;
  const parts = forwardedFor
    .split(",")
    .map((part) => part.trim().toLowerCase());
  const at = parts.length - hops;
  if (at < 0 || parts.lastIndexOf(platformAddress.toLowerCase()) !== at + 1)
    return null;
  return validAddress(parts[at]);
};

/** The fixed start of every line about a caller the proxy does not vouch for, so the lines can be searched and counted. */
export const UNATTRIBUTED_MESSAGE =
  "web caller not attributed: common counts it by this server's own address, shared by every unattributed web caller, not by the visitor's or Cloudflare's edge address";

const WARN_GAP_MS = 60_000;
const warnedSeen = new Map<string, { last: number; count: number }>();

/**
 * Logs at warn at most once a minute for each key, so a flood cannot fill the
 * log; each line says how many such requests came since the previous line for
 * that key (this one included), so the counts add up to every such request up
 * to the latest line.
 */
const warnCounted = (key: string, line: string, now: number): boolean => {
  const seen = warnedSeen.get(key) ?? {
    last: Number.NEGATIVE_INFINITY,
    count: 0,
  };
  seen.count += 1;
  warnedSeen.set(key, seen);
  if (now - seen.last < WARN_GAP_MS) return false;
  console.warn(
    `${line}; ${seen.count} such request${seen.count === 1 ? "" : "s"} since the last line`,
  );
  seen.last = now;
  seen.count = 0;
  return true;
};

/** Logs a request the proxy will not vouch for, once a minute for each reason, with a count. */
export const warnUnattributed = (
  reason: string,
  now: number = Date.now(),
): boolean =>
  warnCounted(
    `unattributed:${reason}`,
    `${UNATTRIBUTED_MESSAGE} (${reason})`,
    now,
  );

/** The fixed start of every line about an address that names a shared hop, so the lines can be searched and counted. */
export const SHARED_HOP_MESSAGE =
  "web caller vouched for as a shared hop: every caller behind that hop shares one sign-in source in common";

/** Logs an address about to be vouched for that names a shared hop, once a minute for each kind and source, with a count. */
export const warnSharedHop = (
  ip: string,
  kind: string,
  source: string,
  now: number = Date.now(),
): boolean =>
  warnCounted(
    `shared-hop:${kind}:${source}`,
    `${SHARED_HOP_MESSAGE} (${ip} is ${kind}, read from ${source})`,
    now,
  );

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

/**
 * Whether the request carries the edge's secret, or the one before a rotation:
 * false with no current secret set, so nothing is proven by default, and an
 * empty previous one matches nothing.
 */
export const originProven = (
  headers: HeaderReader,
  originProofSecret: string,
  previousOriginProofSecret = "",
): boolean => {
  const provided = headers.get(ORIGIN_PROOF_HEADER);
  if (!originProofSecret || !provided) return false;
  const given = sha256(provided);
  const current = timingSafeEqual(given, sha256(originProofSecret));
  const previous =
    timingSafeEqual(given, sha256(previousOriginProofSecret)) &&
    previousOriginProofSecret !== "";
  return current || previous;
};

/** Why a request is not proven, in words that stay the same from line to line. */
const proofProblem = (
  headers: HeaderReader,
  originProofSecret: string,
): string => {
  if (!originProofSecret) return "ORIGIN_PROOF_SECRET is unset";
  return headers.get(ORIGIN_PROOF_HEADER)
    ? "its X-Origin-Proof does not match ORIGIN_PROOF_SECRET"
    : "no X-Origin-Proof on a request from a Cloudflare address";
};

/** The address a request can be proven to come from and where it was read, or null when it cannot be vouched for. */
const provenAddress = (
  headers: HeaderReader,
  hops: number,
  originProofSecret: string,
  previousOriginProofSecret: string,
): { ip: string; source: string } | null => {
  const platformAddress = validAddress(headers.get(PLATFORM_ADDRESS_HEADER));
  if (!originProven(headers, originProofSecret, previousOriginProofSecret)) {
    if (!platformAddress) return null;
    if (!isCloudflareAddress(platformAddress))
      return {
        ip: platformAddress,
        source: "x-fah-client-ip on an unstamped request",
      };
    warnUnattributed(proofProblem(headers, originProofSecret));
    return null;
  }
  const cloudflare = validAddress(headers.get(CLOUDFLARE_VISITOR_HEADER));
  if (cloudflare)
    return { ip: cloudflare, source: "CF-Connecting-IP on a stamped request" };
  const appended = edgeAppendedAddress(
    headers.get("x-forwarded-for"),
    hops,
    platformAddress,
  );
  if (appended)
    return {
      ip: appended,
      source: `X-Forwarded-For at TRUSTED_PROXY_HOPS=${hops} on a stamped request`,
    };
  warnUnattributed(
    `a stamped request without CF-Connecting-IP, and the X-Forwarded-For entry at TRUSTED_PROXY_HOPS=${hops} is not the one the edge appended`,
  );
  return null;
};

/**
 * The address to count a request against, or null when it cannot be vouched
 * for. A request that proves it came through Cloudflare (the stamped
 * ORIGIN_PROOF header) is Cloudflare's CF-Connecting-IP, or without that header
 * the entry the edge appended (edgeAppendedAddress). Any other request is
 * counted by x-fah-client-ip, the peer the platform saw, and every
 * X-Forwarded-For entry and CF-Connecting-IP it sent is ignored, so a caller
 * cannot choose the source it is counted under; except that a peer in
 * Cloudflare's ranges is an edge, not a person (a stamp that did not arrive or
 * did not match, or a Cloudflare customer's traffic sent straight to the
 * hosted.app address), so that request is not vouched for and is logged. An
 * address that names a shared hop (sharedHopKind, platformHopKind) is logged on
 * every path and still sent: the count is shared either way, and the line is
 * the alarm.
 */
export const visitorAddress = (
  headers: HeaderReader,
  hops: number,
  originProofSecret: string,
  previousOriginProofSecret = "",
): string | null => {
  const proven = provenAddress(
    headers,
    hops,
    originProofSecret,
    previousOriginProofSecret,
  );
  if (!proven) return null;
  const kind =
    sharedHopKind(proven.ip) ??
    platformHopKind(proven.ip, headers.get("x-forwarded-for"));
  if (kind) warnSharedHop(proven.ip, kind, proven.source);
  return proven.ip;
};

/** The header value to send, or null when the address cannot be vouched for (see visitorAddress). */
export const clientAddressHeader = (
  headers: HeaderReader,
  hops: number,
  secret: string,
  originProofSecret: string,
  previousOriginProofSecret = "",
): string | null => {
  if (!secret) return null;
  const ip = visitorAddress(
    headers,
    hops,
    originProofSecret,
    previousOriginProofSecret,
  );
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
