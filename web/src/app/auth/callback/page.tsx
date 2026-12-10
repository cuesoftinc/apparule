"use client";

// /auth/callback: the API redirects here with a one-time handoff code after
// Google or Apple sign-in. The code is redeemed once with this tab's verifier, the
// query string is stripped before anything else runs, and the account is
// loaded through the auth context before routing into the app.
import { useCallback, useEffect, useRef, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useAuth } from "@/auth/AuthContext";
import { readCallbackContract } from "@/auth/callback-contract";
import {
  getSsoCompletionErrorMessage,
  getSsoRestartErrorMessage,
} from "@/auth/oauth-errors";
import {
  clearSsoClientState,
  exchangeSsoSelectedChannel,
  readSsoProvider,
  selectSsoExchangeChannel,
  startSso,
  type SsoExchangeChannel,
  type SsoProvider,
} from "@/auth/sso";
import { ApiError } from "@/lib/api";
import { AuthFrame } from "@/components/auth/AuthFrame";
import { Button } from "@/components/ui/Button";
import { Spinner } from "@/components/ui/Spinner";
import {
  clearReturnPath,
  DEFAULT_RETURN_PATH,
  readReturnPath,
} from "@/lib/return-path";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

const CONTRACT_ERROR = N_(
  "This sign-in response is invalid or no longer supported. Please start sign-in again.",
);
const CLEANUP_ERROR = N_(
  "This browser could not secure the sign-in callback. Close this tab and try again.",
);
const ACCOUNT_ERROR = N_(
  "Sign-in completed, but Apparule could not be reached.",
);

type Recovery =
  { kind: "exchange"; selected: SsoExchangeChannel } | { kind: "restart" };

export default function AuthCallbackPage() {
  const t = useT();
  const router = useRouter();
  const { completeSignIn } = useAuth();
  const startedRef = useRef(false);
  const recoveryRef = useRef<Recovery>({ kind: "restart" });
  const providerRef = useRef<SsoProvider>("google");
  const returnRef = useRef<string>(DEFAULT_RETURN_PATH);
  const [error, setError] = useState<string | null>(null);
  const [retryLabel, setRetryLabel] = useState("Start Sign-In Again");

  const showError = useCallback(
    (message: string, label: string, recovery: Recovery) => {
      if (recovery.kind === "restart") clearSsoClientState();
      recoveryRef.current = recovery;
      setRetryLabel(label);
      setError(message);
    },
    [],
  );

  // The channel is pinned in the recovery record so a retry never downgrades a body-bound exchange to the cookie.
  const exchangeAndEnter = useCallback(
    async (selected: SsoExchangeChannel) => {
      try {
        const token = await exchangeSsoSelectedChannel(selected);
        const result = await completeSignIn(token);
        if (!result.ok) {
          showError(ACCOUNT_ERROR, "Retry Completion", {
            kind: "exchange",
            selected,
          });
          return;
        }
        clearReturnPath();
        router.replace(returnRef.current);
      } catch (reason) {
        const retryable =
          (reason instanceof ApiError && reason.status >= 500) ||
          reason instanceof TypeError;
        showError(
          getSsoCompletionErrorMessage(reason, providerRef.current),
          retryable ? "Retry Completion" : "Start Sign-In Again",
          retryable ? { kind: "exchange", selected } : { kind: "restart" },
        );
      }
    },
    [completeSignIn, router, showError],
  );

  useEffect(() => {
    if (startedRef.current) return;
    startedRef.current = true;

    queueMicrotask(() => {
      providerRef.current = readSsoProvider();
      returnRef.current = readReturnPath();
      const { hash, search, pathname } = window.location;
      try {
        window.history.replaceState(window.history.state, "", pathname);
      } catch {
        showError(CLEANUP_ERROR, "Start Sign-In Again", { kind: "restart" });
        return;
      }

      const contract = readCallbackContract(search, hash, providerRef.current);
      if (contract.kind === "invalid") {
        showError(CONTRACT_ERROR, "Start Sign-In Again", { kind: "restart" });
        return;
      }
      if (contract.kind === "oauth-error") {
        showError(contract.message, "Start Sign-In Again", {
          kind: "restart",
        });
        return;
      }

      const selected = selectSsoExchangeChannel(contract.handoff);
      if (!clearSsoClientState()) {
        showError(CLEANUP_ERROR, "Start Sign-In Again", { kind: "restart" });
        return;
      }
      void exchangeAndEnter(selected);
    });
  }, [exchangeAndEnter, showError]);

  const retry = () => {
    const recovery = recoveryRef.current;
    setError(null);
    if (recovery.kind === "exchange") {
      void exchangeAndEnter(recovery.selected);
      return;
    }
    const provider = providerRef.current;
    startSso(provider).catch(() => {
      showError(getSsoRestartErrorMessage(provider), "Start Sign-In Again", {
        kind: "restart",
      });
    });
  };

  if (error) {
    return (
      <AuthFrame>
        <div className="flex flex-col items-stretch gap-4 text-center">
          <h1 className="font-display text-title font-semibold text-text">
            {t("Sign-in was interrupted")}
          </h1>
          <p role="alert" className="text-body text-text-2">
            {error}
          </p>
          <Button kind="secondary" onClick={retry} className="w-full">
            {retryLabel}
          </Button>
          <Link
            href="/signin"
            onClick={clearSsoClientState}
            className="self-center rounded-[4px] text-micro text-link underline underline-offset-2 transition-colors duration-120 ease-standard hover:text-text active:opacity-70 motion-reduce:transition-none"
          >
            {t("Back to Sign In")}
          </Link>
        </div>
      </AuthFrame>
    );
  }

  return (
    <AuthFrame busy>
      <div className="flex justify-center py-24">
        <Spinner size={28} kind="gradient" />
        <span className="sr-only">{t("Completing sign-in…")}</span>
      </div>
    </AuthFrame>
  );
}
