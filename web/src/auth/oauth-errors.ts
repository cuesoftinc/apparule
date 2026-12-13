// Messages for the error codes the API puts on the sign-in redirect and for
// a failed handoff exchange, named for the provider the tab started.
import { ApiError } from "@/lib/api";
import type { SsoProvider } from "./sso";
import { tNow } from "@/i18n/marker";

const PROVIDER_NAMES: Record<SsoProvider, string> = {
  google: "Google",
  apple: "Apple",
};

function providerMessages(name: string): Map<string, string> {
  return new Map<string, string>([
    [
      "access_denied",
      `${name} sign-in was cancelled. You can try again when you are ready.`,
    ],
    ["missing_state", "Your sign-in session expired. Please try again."],
    [
      "invalid_state",
      "Your sign-in session could not be verified. Please try again.",
    ],
    ["expired_state", "Your sign-in session expired. Please try again."],
    ["missing_code", `${name} did not complete sign-in. Please try again.`],
    [
      "sso_failed",
      `${name} sign-in is temporarily unavailable. Please try again.`,
    ],
    [
      "server_error",
      `${name} sign-in is temporarily unavailable. Please try again.`,
    ],
    [
      "temporarily_unavailable",
      `${name} sign-in is temporarily unavailable. Please try again.`,
    ],
    [
      "account_disabled",
      "This account has been disabled. Contact support if this is unexpected.",
    ],
  ]);
}

// Only Apple sign-in can refuse an address on an account tied to another ID.
const OAUTH_ERROR_MESSAGES: Record<SsoProvider, Map<string, string>> = {
  google: providerMessages(PROVIDER_NAMES.google),
  apple: providerMessages(PROVIDER_NAMES.apple).set(
    "account_conflict",
    "This email already belongs to an Apparule account linked to a different Apple ID. Contact support to merge them.",
  ),
};

function defaultOAuthError(provider: SsoProvider): string {
  return tNow("{value} sign-in could not be completed. Please try again.", {
    value: PROVIDER_NAMES[provider],
  });
}

/** The message shown when the provider's flow could not be started again. */
export function getSsoRestartErrorMessage(provider: SsoProvider): string {
  return tNow("{value} sign-in could not restart. Please try again.", {
    value: PROVIDER_NAMES[provider],
  });
}

export function getOAuthRedirectErrorMessage(
  searchParams: URLSearchParams,
  provider: SsoProvider = "google",
): string | null {
  const code = searchParams.get("error")?.trim().toLowerCase();
  const hasDetail =
    Boolean(searchParams.get("error_description")?.trim()) ||
    Boolean(searchParams.get("message")?.trim());
  if (!code && !hasDetail) return null;
  return (
    (code && OAUTH_ERROR_MESSAGES[provider].get(code)) ||
    defaultOAuthError(provider)
  );
}

export function getSsoCompletionErrorMessage(
  error: unknown,
  provider: SsoProvider = "google",
): string {
  if (error instanceof ApiError) {
    if (error.code === "handoff_invalid") {
      return tNow(
        "Your sign-in session expired or was already used. Please try again.",
      );
    }
    if (error.status >= 500) {
      return tNow(
        "{value} sign-in is temporarily unavailable. Please try again.",
        { value: PROVIDER_NAMES[provider] },
      );
    }
  }
  if (error instanceof TypeError) {
    return tNow(
      "We could not reach Apparule. Check your connection and try again.",
    );
  }
  return defaultOAuthError(provider);
}
