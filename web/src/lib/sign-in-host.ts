// Sign-in finishes on the host that owns the provider callback (the API's
// GOOGLE_REDIRECT_URI and APPLE_REDIRECT_URI). The state a sign-in saves
// before it leaves for Google or Apple belongs to one host, so one started on
// staging.apparule.com and returned to apparule.cuesoft.io ends in "Sign-in was
// interrupted". A visitor who opens /signin on any other host of the app is
// moved, by a full-page redirect, to the callback host's /signin, with the
// return path and any message kept, before a sign-in can start.

/** Marks a request that has already moved once, so two hosts that each think the other owns the callback never loop. */
export const MOVED_PARAM = "sso_host";

const LOOPBACK = new Set(["localhost", "127.0.0.1", "[::1]"]);

const hostnameOf = (host: string) =>
  host.trim().toLowerCase().replace(/:\d+$/, "");

/** Where /signin should send this request, or null when it may start here. */
export function signInHostRedirect({
  callbackOrigin,
  requestHost,
  query,
}: {
  /** The origin the API's provider callbacks land on; unknown, nothing moves. */
  callbackOrigin: string | undefined;
  /** The host the visitor reached (X-Forwarded-Host, else Host). */
  requestHost: string | null | undefined;
  query: Record<string, string | string[] | undefined>;
}): string | null {
  if (!callbackOrigin || !requestHost || query[MOVED_PARAM]) return null;
  let target: URL;
  try {
    target = new URL(callbackOrigin);
  } catch {
    return null;
  }
  // a local stack names localhost where a browser may as well use 127.0.0.1
  if (LOOPBACK.has(target.hostname)) return null;
  // a port alone does not make another host: localhost:3000 beside the API's localhost:8080
  if (hostnameOf(requestHost) === target.hostname) return null;
  const params = new URLSearchParams();
  for (const [key, value] of Object.entries(query)) {
    if (typeof value === "string") params.set(key, value);
    else if (Array.isArray(value)) for (const v of value) params.append(key, v);
  }
  params.set(MOVED_PARAM, "1");
  return `${target.origin}/signin?${params.toString()}`;
}
