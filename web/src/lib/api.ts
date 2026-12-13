// HTTP transport for the repository layer (src/models/repositories — the
// ONLY layer that talks to the network, per the web standard's MVC rule).
//
// TEST_MODE (NEXT_PUBLIC_TEST_MODE=true) targets the in-app mock server at
// /api/mock; otherwise the same-origin /api proxy (src/app/api/v1), which
// forwards to api/common and api/uploads, with the API's session token as the
// bearer, or its session cookie after a reload (system-design.md §8).
import { env } from "@/config/env";
import { activeLocale } from "@/i18n/active";
import { browserLog } from "@/lib/browser-log";
import { newRequestId, responseRequestId } from "@/lib/request-id";

/** Ecosystem error envelope: `{"error": {"code", "message", "details?"}}` (api.md §4). */
export interface ErrorEnvelope {
  error: {
    code: string;
    message: string;
    details?: Record<string, unknown>;
  };
}

export class ApiError extends Error {
  readonly code: string;
  readonly status: number;
  readonly details?: Record<string, unknown>;
  /** X-Request-Id of the call, the id every API log line of it carries. */
  readonly requestId?: string;
  /** Whole seconds the API asked the caller to wait (Retry-After), when it said. */
  readonly retryAfter?: number;

  constructor(
    code: string,
    message: string,
    status: number,
    details?: Record<string, unknown>,
    requestId?: string,
    retryAfter?: number,
  ) {
    super(message);
    this.name = "ApiError";
    this.code = code;
    this.status = status;
    this.details = details;
    this.requestId = requestId;
    this.retryAfter = retryAfter;
    if (requestId) {
      // Datadog RUM reads `dd_context` off any error it collects (an uncaught
      // one, a rejected promise, an error boundary), so the id travels with it.
      Object.defineProperty(this, "dd_context", {
        value: { request_id: requestId, status, code },
      });
    }
  }
}

/**
 * Reports a failed call to Datadog logs with its request id: a server error or
 * a call that got no answer. A 4xx is the API refusing a request on purpose
 * (validation, sign-in, limits) and stays with the screen that asked. Nothing
 * is sent in TEST_MODE.
 */
function reportFailedCall(
  method: string,
  path: string,
  requestId: string,
  failure: { status?: number; code: string },
): void {
  if (env.testMode) return;
  browserLog.error("api.call_failed", {
    attributes: {
      request_id: requestId,
      method,
      route: path.split("?")[0],
      status: failure.status ?? 0,
      code: failure.code,
    },
  });
}

/**
 * The 403 reason for a 13 to 17 account whose parent or guardian has not
 * approved it; every such refusal is also dispatched on `window` under this
 * name, so the shell can say why wherever the action was tried.
 */
export const PARENT_CONSENT_PENDING = "parent_consent_pending";

/**
 * Dispatched on `window` when the API answers a request that carried a
 * session with `token_expired` or `unauthenticated`: the session has ended.
 */
export const SESSION_EXPIRED = "apparule:session-expired";
const SESSION_ENDED_CODES = new Set(["token_expired", "unauthenticated"]);

/** The wait a response asks for in whole seconds: Retry-After as a number, else undefined. */
function retryAfterSeconds(res: Response): number | undefined {
  const raw = res.headers.get("retry-after")?.trim();
  if (!raw || !/^\d+$/.test(raw)) return undefined;
  return Number(raw);
}

export function apiBasePath(): string {
  return env.testMode ? "/api/mock" : "/api";
}

/**
 * The bearer token source, set by the SsoAuthProvider (auth/). Kept as
 * an injected function so this transport stays free of auth imports.
 */
let tokenSource: (() => Promise<string | null>) | null = null;

export function setTokenSource(source: (() => Promise<string | null>) | null) {
  tokenSource = source;
}

/**
 * Part of the TEST_MODE mock seam (web-implementation.md §5 seam 2): the QA
 * loop can act as another seeded persona by setting
 * `sessionStorage["apparule.testmode.actor"]` — the mock server honors the
 * `x-mock-actor` header; real-backend mode never sends it.
 */
function testModeActor(): string | null {
  if (!env.testMode || typeof window === "undefined") return null;
  try {
    return window.sessionStorage.getItem("apparule.testmode.actor");
  } catch {
    return null;
  }
}

export interface ApiRequestInit extends RequestInit {
  /** JSON body convenience — serialized and content-typed automatically. */
  json?: unknown;
  /** Sent share of an upload body, 0 to 1 (fetch cannot report it). */
  onUploadProgress?: (fraction: number) => void;
}

/** fetch for an upload that reports the share sent (a Response comes back). */
function uploadWithProgress(
  url: string,
  init: {
    method: string;
    headers: Record<string, string>;
    body: BodyInit;
    onProgress: (fraction: number) => void;
    signal?: AbortSignal | null;
  },
): Promise<Response> {
  return new Promise((resolve, reject) => {
    const xhr = new XMLHttpRequest();
    xhr.open(init.method, url);
    for (const [name, value] of Object.entries(init.headers)) {
      xhr.setRequestHeader(name, value);
    }
    xhr.upload.onprogress = (event) => {
      if (event.lengthComputable && event.total > 0) {
        init.onProgress(event.loaded / event.total);
      }
    };
    xhr.onload = () => {
      init.onProgress(1);
      const empty = xhr.status === 204 || xhr.status === 205;
      resolve(
        new Response(empty ? null : xhr.responseText, { status: xhr.status }),
      );
    };
    xhr.onerror = () => reject(new TypeError("Network request failed"));
    xhr.onabort = () => reject(new DOMException("Aborted", "AbortError"));
    init.signal?.addEventListener("abort", () => xhr.abort());
    xhr.send(init.body as XMLHttpRequestBodyInit);
  });
}

/** GETs in flight by url, caller and language, so concurrent identical reads share one call. */
const sharedReads = new Map<string, Promise<{ res: Response; text: string }>>();

/**
 * Perform a request against the versioned API surface.
 * `path` is relative to the base, e.g. `/v1/feed`; an absolute `/api/…`
 * path (an upload ticket's URL) is used as is.
 */
export async function apiFetch<T>(
  path: string,
  init: ApiRequestInit = {},
): Promise<T> {
  const { json, headers, onUploadProgress, ...rest } = init;
  const actor = testModeActor();
  // Upload-Ticket requests carry only their ticket (S-15), never a user token.
  const ticketed =
    headers !== undefined &&
    "Upload-Ticket" in (headers as Record<string, string>);
  const token =
    !env.testMode && !ticketed && tokenSource ? await tokenSource() : null;
  const url = path.startsWith("/api/") ? path : `${apiBasePath()}${path}`;
  const requestId = newRequestId();
  const requestHeaders: Record<string, string> = {
    "x-request-id": requestId,
    // The language the page is in: a sign-in gives a new account this language and the emailed code is written in it.
    "accept-language": activeLocale(),
    ...(json !== undefined ? { "Content-Type": "application/json" } : {}),
    ...(actor ? { "x-mock-actor": actor } : {}),
    ...(token ? { Authorization: `Bearer ${token}` } : {}),
    ...((headers ?? {}) as Record<string, string>),
  };
  const method =
    rest.method ?? (onUploadProgress && rest.body ? "POST" : "GET");
  const exchange = async (): Promise<{ res: Response; text: string }> => {
    let sent: Response;
    try {
      sent =
        onUploadProgress && rest.body
          ? await uploadWithProgress(url, {
              method,
              headers: requestHeaders,
              body: rest.body,
              onProgress: onUploadProgress,
              signal: rest.signal,
            })
          : await fetch(url, {
              ...rest,
              headers: requestHeaders,
              ...(json !== undefined ? { body: JSON.stringify(json) } : {}),
            });
    } catch (failure) {
      const aborted =
        failure instanceof DOMException && failure.name === "AbortError";
      if (!aborted) {
        reportFailedCall(method, path, requestId, { code: "network_error" });
      }
      throw failure;
    }
    return { res: sent, text: sent.status === 204 ? "" : await sent.text() };
  };

  // A read already in flight is shared, so screens that ask for the same data
  // at once cost one call; any write ends the sharing, so a read after it is fresh.
  const shareKey =
    method === "GET" && !rest.body && !rest.signal && !onUploadProgress
      ? [
          url,
          token ?? "",
          actor ?? "",
          JSON.stringify(headers ?? {}),
          requestHeaders["accept-language"],
        ].join("\n")
      : null;
  if (method !== "GET") sharedReads.clear();
  let flight = shareKey ? sharedReads.get(shareKey) : undefined;
  if (!flight) {
    flight = exchange();
    if (shareKey) {
      sharedReads.set(shareKey, flight);
      const forget = () => {
        if (sharedReads.get(shareKey) === flight) sharedReads.delete(shareKey);
      };
      flight.then(forget, forget);
    } else if (method !== "GET") {
      const forget = () => sharedReads.clear();
      flight.then(forget, forget);
    }
  }
  const { res, text } = await flight;

  if (res.status === 204) {
    return undefined as T;
  }

  let parsed: unknown = undefined;
  if (text.length > 0) {
    try {
      parsed = JSON.parse(text);
    } catch {
      parsed = undefined;
    }
  }

  if (!res.ok) {
    const failedId = responseRequestId(res, requestId);
    const envelope = parsed as ErrorEnvelope | undefined;
    if (envelope && typeof envelope === "object" && envelope.error?.code) {
      if (
        res.status === 403 &&
        envelope.error.details?.reason === PARENT_CONSENT_PENDING &&
        typeof window !== "undefined"
      ) {
        window.dispatchEvent(new Event(PARENT_CONSENT_PENDING));
      }
      if (
        res.status === 401 &&
        !ticketed &&
        SESSION_ENDED_CODES.has(envelope.error.code) &&
        typeof window !== "undefined"
      ) {
        window.dispatchEvent(new Event(SESSION_EXPIRED));
      }
      // A failure always carries a message: an empty one reads as no error
      // to every `error ? … : …` view and drew the empty state on a 500.
      if (res.status >= 500) {
        reportFailedCall(method, path, failedId, {
          status: res.status,
          code: envelope.error.code,
        });
      }
      throw new ApiError(
        envelope.error.code,
        envelope.error.message || `API ${path} failed`,
        res.status,
        envelope.error.details,
        failedId,
        retryAfterSeconds(res),
      );
    }
    if (res.status >= 500) {
      reportFailedCall(method, path, failedId, {
        status: res.status,
        code: "unknown_error",
      });
    }
    throw new ApiError(
      "unknown_error",
      `API ${path} failed`,
      res.status,
      undefined,
      failedId,
      retryAfterSeconds(res),
    );
  }

  return parsed as T;
}

/**
 * GET a file the bearer guards (a CSV attachment) and return its bytes. A
 * refusal throws the same ApiError as apiFetch.
 */
export async function apiFetchBlob(path: string): Promise<Blob> {
  const actor = testModeActor();
  const token = !env.testMode && tokenSource ? await tokenSource() : null;
  const res = await fetch(`${apiBasePath()}${path}`, {
    headers: {
      "x-request-id": newRequestId(),
      ...(actor ? { "x-mock-actor": actor } : {}),
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    },
  });
  if (res.ok) return res.blob();
  let envelope: ErrorEnvelope | undefined;
  try {
    envelope = JSON.parse(await res.text()) as ErrorEnvelope;
  } catch {
    envelope = undefined;
  }
  throw new ApiError(
    envelope?.error?.code ?? "unknown_error",
    envelope?.error?.message || `API ${path} failed`,
    res.status,
    envelope?.error?.details,
  );
}

/** Cursor-paginated list shape (api.md §4 — `?cursor=` + `limit`). */
export interface Page<T> {
  items: T[];
  next_cursor: string | null;
}
