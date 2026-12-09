"use client";

// EmailCodeForm — sign in with a six-digit code sent by email. Two steps on
// one surface: the address, then the code. The API answers the same for any
// address, so the second step never says whether an account exists.
import { useEffect, useRef, useState, type FormEvent } from "react";
import { useRouter } from "next/navigation";
import clsx from "clsx";
import { useAuth } from "@/auth/AuthContext";
import { safeReturnPath } from "@/lib/return-path";
import {
  EMAIL_CODE_PATTERN,
  looksLikeEmail,
  looksLikePhone,
} from "@/auth/email-code";
import { env } from "@/config/env";
import { Button } from "@/components/ui/Button";
import { HumanCheck } from "@/components/ui/HumanCheck";
import { Input } from "@/components/ui/Input";
import { useT } from "@/i18n/I18nProvider";

// How long a request waits for the human check before it goes without a proof.
const CHECK_WAIT_MS = 20_000;

export interface EmailCodeFormProps {
  /** Route pushed after a successful sign-in. */
  redirectTo?: string;
  className?: string;
  /** The code goes by email (default) or by text message. */
  channel?: "email" | "phone";
}

export function EmailCodeForm({
  redirectTo = "/dashboard",
  className,
  channel = "email",
}: EmailCodeFormProps) {
  const t = useT();
  const phone = channel === "phone";
  const router = useRouter();
  const {
    requestEmailCode,
    verifyEmailCode,
    requestPhoneCode,
    verifyPhoneCode,
  } = useAuth();
  const [step, setStep] = useState<"email" | "code">("email");
  const [email, setEmail] = useState("");
  const [code, setCode] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [resendIn, setResendIn] = useState(0);
  const siteKey = env.turnstileSiteKey;
  const [proofToken, setProofToken] = useState<string | null>(null);
  const [checkFailed, setCheckFailed] = useState(false);
  const [resetSignal, setResetSignal] = useState(0);
  const waitingForToken = useRef(false);
  const waitTimer = useRef<number | null>(null);

  useEffect(
    () => () => {
      if (waitTimer.current !== null) window.clearTimeout(waitTimer.current);
    },
    [],
  );

  useEffect(() => {
    if (resendIn <= 0) return;
    const timer = window.setTimeout(() => setResendIn((n) => n - 1), 1_000);
    return () => window.clearTimeout(timer);
  }, [resendIn]);

  async function dispatchCode(token: string | null) {
    setBusy(true);
    setError(null);
    const result = await (phone ? requestPhoneCode : requestEmailCode)(
      email.trim(),
      token ? { platform: "web", token } : undefined,
    );
    setBusy(false);
    if (token) {
      // a Turnstile token is good for one request: run the check again
      setProofToken(null);
      setResetSignal((n) => n + 1);
    }
    if (!result.ok) {
      setError(result.message);
      return;
    }
    setCode("");
    setResendIn(result.resendAfter);
    setStep("code");
  }

  async function sendCode() {
    if (busy) return;
    if (!(phone ? looksLikePhone(email) : looksLikeEmail(email))) {
      setError(
        phone
          ? "Enter your number with its country code, like +2348012345678."
          : "Enter a valid email address.",
      );
      return;
    }
    if (siteKey && !proofToken && !checkFailed) {
      // the check is still running: send as soon as it hands over its token
      waitingForToken.current = true;
      setBusy(true);
      setError(null);
      waitTimer.current = window.setTimeout(
        () => stopWaiting(() => dispatchCode(null)),
        CHECK_WAIT_MS,
      );
      return;
    }
    await dispatchCode(proofToken);
  }

  function stopWaiting(then: () => Promise<void>) {
    if (!waitingForToken.current) return;
    waitingForToken.current = false;
    if (waitTimer.current !== null) window.clearTimeout(waitTimer.current);
    waitTimer.current = null;
    void then();
  }

  function onProofToken(token: string | null) {
    setProofToken(token);
    if (token) stopWaiting(() => dispatchCode(token));
  }

  function onCheckUnavailable() {
    // the API decides whether a request without the proof is allowed
    setCheckFailed(true);
    stopWaiting(() => dispatchCode(null));
  }

  async function submitCode() {
    if (busy) return;
    if (!EMAIL_CODE_PATTERN.test(code)) {
      setError(
        phone
          ? "Enter the six-digit code from the text message."
          : "Enter the six-digit code from the email.",
      );
      return;
    }
    setBusy(true);
    setError(null);
    const result = await (phone ? verifyPhoneCode : verifyEmailCode)(
      email.trim(),
      code,
    );
    if (result.ok) {
      router.push(safeReturnPath(redirectTo));
      return; // keep the busy state through the navigation
    }
    setBusy(false);
    setError(result.message);
  }

  function onSubmit(event: FormEvent) {
    event.preventDefault();
    void (step === "email" ? sendCode() : submitCode());
  }

  return (
    <form
      onSubmit={onSubmit}
      noValidate
      className={clsx("flex flex-col items-stretch gap-3", className)}
    >
      {step === "email" ? (
        <Input
          type={phone ? "tel" : "email"}
          autoComplete={phone ? "tel" : "email"}
          inputMode={phone ? "tel" : "email"}
          aria-label={phone ? t("Phone number") : t("Email address")}
          placeholder={phone ? "+234 801 234 5678" : t("you@example.com")}
          value={email}
          onChange={(e) => setEmail(e.target.value)}
          disabled={busy}
        />
      ) : (
        <>
          <p className="text-center text-caption text-text-2">
            {phone
              ? t("We texted a six-digit code to")
              : t("We sent a six-digit code to")}{" "}
            <span className="font-semibold text-text">{email.trim()}</span>.
          </p>
          <Input
            inputMode="numeric"
            autoComplete="one-time-code"
            aria-label={t("Six-digit code")}
            placeholder="123456"
            maxLength={6}
            value={code}
            onChange={(e) => setCode(e.target.value.replace(/\D/g, ""))}
            disabled={busy}
          />
        </>
      )}

      {siteKey ? (
        <HumanCheck
          siteKey={siteKey}
          onToken={onProofToken}
          onUnavailable={onCheckUnavailable}
          resetSignal={resetSignal}
        />
      ) : null}

      {error ? (
        <p role="alert" className="text-center text-caption text-error">
          {error}
        </p>
      ) : null}

      <Button
        type="submit"
        kind="quiet"
        loading={busy}
        className="h-12 w-full cursor-pointer"
      >
        {step === "email"
          ? phone
            ? t("Continue with Phone")
            : t("Continue with Email")
          : t("Sign In")}
      </Button>

      {step === "code" ? (
        <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1 text-micro">
          <button
            type="button"
            onClick={() => {
              setStep("email");
              setCode("");
              setError(null);
            }}
            className="cursor-pointer text-link underline underline-offset-2 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent-start"
          >
            {phone ? t("Use a Different Number") : t("Use a Different Email")}
          </button>
          <button
            type="button"
            onClick={() => void sendCode()}
            disabled={busy || resendIn > 0}
            className="cursor-pointer text-link underline underline-offset-2 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent-start disabled:cursor-not-allowed disabled:opacity-40"
          >
            {resendIn > 0
              ? t("Send a New Code ({resendIn}s)", { resendIn: resendIn })
              : t("Send a New Code")}
          </button>
        </div>
      ) : null}
    </form>
  );
}
