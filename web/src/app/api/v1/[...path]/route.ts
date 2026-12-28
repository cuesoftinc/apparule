/**
 * /api/v1/* proxy: the browser talks only to the web origin, and this
 * route handler forwards to the backend the way the load balancer does in
 * cloud (system-design.md §7.1): /api/v1/uploads to api/uploads,
 * everything else to api/common. The URLs are read per request
 * (API_URL, UPLOADS_URL), so one build runs in compose and cloud.
 *
 * Server-side code, not a view: no auth logic here. The bearer token, the
 * upload ticket, the session cookie and the SSO redirects pass through
 * untouched and the services check them.
 */

import { serverEnv } from "@/config/env";
import {
  CLIENT_ADDRESS_HEADER,
  clientAddressHeader,
} from "@/lib/client-address";

export const dynamic = "force-dynamic";

/** Request headers the backend contract uses (engineering.md §CORS). */
const FORWARD_REQUEST = [
  "authorization",
  "cookie",
  "origin",
  "sec-fetch-site",
  "user-agent",
  "x-forwarded-for",
  "content-type",
  "idempotency-key",
  "upload-ticket",
  "x-request-id",
  // The language the page is in: server text for the account (the sign-in email, notifications) follows it.
  "accept-language",
  // The app store a native build came from: common sells promotion to it
  // only where that store allows (buy_promotion).
  "x-apparule-store",
  // The newer answers the client can act on (body_choice_required on a
  // portrait): an app built before one gets the older answer.
  "x-apparule-handles",
];
/** Response headers the client reads. */
const FORWARD_RESPONSE = [
  "content-type",
  "retry-after",
  "x-request-id",
  "content-disposition",
  "location",
];

// The proxy's own answer carries the caller's request id, as the API's does,
// so a call that never reached the API still joins the browser's report.
const backendUnavailable = (request: Request) => {
  const id = request.headers.get("x-request-id")?.trim();
  return Response.json(
    {
      error: {
        code: "backend_unavailable",
        message: "The Apparule API is not reachable",
        details: {},
      },
    },
    {
      status: 502,
      ...(id && id.length <= 64 ? { headers: { "x-request-id": id } } : {}),
    },
  );
};

const proxy = async (
  request: Request,
  { params }: { params: Promise<{ path: string[] }> },
) => {
  const { path } = await params;
  const {
    apiUrl,
    uploadsUrl,
    trustedProxyHops,
    clientAddressSecret,
    originProofSecret,
    originProofSecretPrevious,
  } = serverEnv();
  const base = path[0] === "uploads" ? uploadsUrl : apiUrl;
  if (!base) return backendUnavailable(request);
  const incoming = new URL(request.url);
  const target = `${base}/api/v1/${path.map(encodeURIComponent).join("/")}${incoming.search}`;

  const headers = new Headers();
  for (const name of FORWARD_REQUEST) {
    const value = request.headers.get(name);
    if (value) headers.set(name, value);
  }

  // The uploads gateway authenticates by ticket and never sees the session cookie.
  if (path[0] === "uploads") headers.delete("cookie");

  // Common sees this server's egress as the caller, so it is told the real
  // address, signed. A browser can never send this header: it is not in
  // FORWARD_REQUEST.
  const caller = clientAddressHeader(
    request.headers,
    trustedProxyHops,
    clientAddressSecret,
    originProofSecret,
    originProofSecretPrevious,
  );
  if (caller && path[0] !== "uploads")
    headers.set(CLIENT_ADDRESS_HEADER, caller);

  const hasBody = request.method !== "GET" && request.method !== "HEAD";
  let upstream: Response;
  try {
    upstream = await fetch(target, {
      method: request.method,
      headers,
      body: hasBody ? request.body : undefined,
      // Stream the body (two 10 MB photos) instead of buffering.
      ...(hasBody ? { duplex: "half" } : {}),
      cache: "no-store",
      redirect: "manual",
    } as RequestInit);
  } catch {
    return backendUnavailable(request);
  }

  // a page load asking who is signed in: no session is an empty 204, so a visitor's console shows no failed request
  if (request.headers.get("x-session-probe") === "1" && upstream.status === 401)
    return new Response(null, { status: 204 });

  const responseHeaders = new Headers();
  for (const name of FORWARD_RESPONSE) {
    const value = upstream.headers.get(name);
    if (value) responseHeaders.set(name, value);
  }
  for (const cookie of upstream.headers.getSetCookie()) {
    responseHeaders.append("set-cookie", cookie);
  }
  return new Response(upstream.body, {
    status: upstream.status,
    headers: responseHeaders,
  });
};

export const GET = proxy;
export const POST = proxy;
export const PUT = proxy;
export const PATCH = proxy;
export const DELETE = proxy;
