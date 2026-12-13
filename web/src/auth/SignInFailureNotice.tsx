"use client";

// The sign-in redirect's failure notice, named for the provider this tab
// started (Google when none is recorded).
import { useSyncExternalStore } from "react";
import { getOAuthRedirectErrorMessage } from "@/auth/oauth-errors";
import { readSsoProvider, type SsoProvider } from "@/auth/sso";

const subscribe = () => () => {};
const serverProvider = (): SsoProvider => "google";

export function SignInFailureNotice({ query }: { query: string }) {
  const provider = useSyncExternalStore(
    subscribe,
    readSsoProvider,
    serverProvider,
  );
  const failure = getOAuthRedirectErrorMessage(
    new URLSearchParams(query),
    provider,
  );
  if (!failure) return null;
  return (
    <p role="alert" className="text-center text-caption text-text-2">
      {failure}
    </p>
  );
}
