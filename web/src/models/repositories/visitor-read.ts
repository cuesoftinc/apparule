// A server-side read of api/common as a visitor with no session, for the link
// previews of the public pages (/p/{id}, /u/{username}). Runs in the Next
// server, never the browser; anything but a 200 is null.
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

/** GET /v1{path} as a reader with no session; null for anything but a 200. */
export async function readAsVisitor<T>(
  path: string,
  caller: CallerHeaders,
): Promise<T | null> {
  const url = visitorUrl(path, caller);
  if (!url) return null;
  const { trustedProxyHops, clientAddressSecret, originProofSecret } =
    serverEnv();
  // Common counts anonymous reads per caller address; without the signed
  // address every link preview would share this server's one allowance.
  const address = env.testMode
    ? null
    : clientAddressHeader(
        caller,
        trustedProxyHops,
        clientAddressSecret,
        originProofSecret,
      );
  try {
    const res = await fetch(url, {
      headers: address ? { [CLIENT_ADDRESS_HEADER]: address } : {},
      cache: "no-store",
      signal: AbortSignal.timeout(TIMEOUT_MS),
    });
    if (!res.ok) return null;
    return (await res.json()) as T;
  } catch {
    return null;
  }
}
