// HTTP transport for the repository layer (src/models/repositories — the
// ONLY layer that talks to the network, per the web standard's MVC rule).
//
// TEST_MODE (NEXT_PUBLIC_TEST_MODE=true) targets the in-app mock server at
// /api/mock; otherwise the same-origin /api proxy (src/app/api/v1), which
// forwards to api/common and api/uploads, with the API's session token as the
// bearer, or its session cookie after a reload (system-design.md §8).
import { env } from "@/config/env";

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

  constructor(
    code: string,
    message: string,
    status: number,
    details?: Record<string, unknown>,
  ) {
    super(message);
    this.name = "ApiError";
    this.code = code;
    this.status = status;
    this.details = details;
  }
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
  const requestHeaders: Record<string, string> = {
    ...(json !== undefined ? { "Content-Type": "application/json" } : {}),
    ...(actor ? { "x-mock-actor": actor } : {}),
    ...(token ? { Authorization: `Bearer ${token}` } : {}),
    ...((headers ?? {}) as Record<string, string>),
  };
  const res =
    onUploadProgress && rest.body
      ? await uploadWithProgress(url, {
          method: rest.method ?? "POST",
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

  if (res.status === 204) {
    return undefined as T;
  }

  const text = await res.text();
  let parsed: unknown = undefined;
  if (text.length > 0) {
    try {
      parsed = JSON.parse(text);
    } catch {
      parsed = undefined;
    }
  }

  if (!res.ok) {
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
      throw new ApiError(
        envelope.error.code,
        envelope.error.message || `API ${path} failed`,
        res.status,
        envelope.error.details,
      );
    }
    throw new ApiError("unknown_error", `API ${path} failed`, res.status);
  }

  return parsed as T;
}

/** Cursor-paginated list shape (api.md §4 — `?cursor=` + `limit`). */
export interface Page<T> {
  items: T[];
  next_cursor: string | null;
}
