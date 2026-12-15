// Server-only: which sign-in methods the API offers, read from
// GET /api/v1/auth/providers (public, booleans only) so the sign-in page shows
// Apple's button only when the API has Sign in with Apple configured.
import { env, serverEnv } from "@/config/env";

export interface SignInProviders {
  google: boolean;
  apple: boolean;
  email: boolean;
  phone: boolean;
  /** The origin the provider callbacks land on: sign-in has to start there. */
  callbackOrigin?: string;
}

/** TEST_MODE has no API: every method shows, as the mock account signs in with each. */
const TEST_MODE_PROVIDERS: SignInProviders = {
  google: true,
  apple: true,
  email: true,
  phone: true,
};

/** An unreachable or unreadable API hides Apple and leaves the others as they are. */
const UNKNOWN_PROVIDERS: SignInProviders = {
  google: true,
  apple: false,
  email: true,
  phone: false,
};

export const signInProviders = async ({
  testMode = env.testMode,
  apiUrl = serverEnv().apiUrl ?? null,
  fetchImpl = fetch,
  timeoutMs = 2000,
}: {
  testMode?: boolean;
  apiUrl?: string | null;
  fetchImpl?: typeof fetch;
  timeoutMs?: number;
} = {}): Promise<SignInProviders> => {
  if (testMode) return TEST_MODE_PROVIDERS;
  if (!apiUrl) return UNKNOWN_PROVIDERS;
  try {
    const response = await fetchImpl(`${apiUrl}/api/v1/auth/providers`, {
      next: { revalidate: 60 },
      signal: AbortSignal.timeout(timeoutMs),
    });
    if (!response.ok) return UNKNOWN_PROVIDERS;
    const body = (await response.json()) as Partial<
      Record<keyof SignInProviders | "callback_origin", unknown>
    > | null;
    const callbackOrigin = originOrUndefined(body?.callback_origin);
    return {
      google: body?.google !== false,
      apple: body?.apple === true,
      email: body?.email !== false,
      phone: body?.phone === true,
      ...(callbackOrigin ? { callbackOrigin } : {}),
    };
  } catch {
    return UNKNOWN_PROVIDERS;
  }
};

/** The origin of an http(s) address the API named, or nothing. */
function originOrUndefined(value: unknown): string | undefined {
  if (typeof value !== "string") return undefined;
  try {
    const url = new URL(value);
    return url.protocol === "https:" || url.protocol === "http:"
      ? url.origin
      : undefined;
  } catch {
    return undefined;
  }
}
