"use client";

// IdentifierCodeForm — sign in with a six-digit code sent by email or by text
// message. Two steps on one surface: one field for an email or a phone number
// (the kind is read from what is typed), then the code. The API answers the
// same for any address, so the second step never says whether an account
// exists.
import { Pressable } from "./Pressable";
import { useEffect, useRef, useState, type FormEvent } from "react";
import { useRouter } from "next/navigation";
import clsx from "clsx";
import { useAuth } from "@/auth/AuthContext";
import { safeReturnPath } from "@/lib/return-path";
import { EMAIL_CODE_PATTERN } from "@/auth/email-code";
import {
  browserRegion,
  identifierKind,
  resolveIdentifier,
  type IdentifierProblem,
} from "@/auth/identifier";
import { env } from "@/config/env";
import { Button } from "@/components/ui/Button";
import { HumanCheck } from "@/components/ui/HumanCheck";
import { Input } from "@/components/ui/Input";
import { useT } from "@/i18n/I18nProvider";

// How long a request waits for the human check before it goes without a proof.
const CHECK_WAIT_MS = 20_000;

export interface IdentifierCodeFormProps {
  /** Route pushed after a successful sign-in. */
  redirectTo?: string;
  className?: string;
  /** The deployment can text a code; without it the field takes an email only. */
  phoneEnabled?: boolean;
}

/** Where a code went: the kind of address and the address itself (a phone number as E.164). */
interface Target {
  kind: "email" | "phone";
  value: string;
}

export function IdentifierCodeForm({
  redirectTo = "/dashboard",
  className,
  phoneEnabled = false,
}: IdentifierCodeFormProps) {
  const t = useT();
  const router = useRouter();
  const {
    requestEmailCode,
    verifyEmailCode,
    requestPhoneCode,
    verifyPhoneCode,
  } = useAuth();
  const [step, setStep] = useState<"identifier" | "code">("identifier");
  const [typed, setTyped] = useState("");
  const field = useRef<HTMLInputElement>(null);
  const [target, setTarget] = useState<Target | null>(null);
  const targetRef = useRef<Target | null>(null);
  const kind = identifierKind(typed);
  const phone = target?.kind === "phone";
  const [code, setCode] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  // A problem with the typed value lasts only while the value still has it.
  const [problem, setProblem] = useState<IdentifierProblem | null>(null);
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
    const to = targetRef.current;
    if (!to) return;
    setBusy(true);
    setError(null);
    const result = await (
      to.kind === "phone" ? requestPhoneCode : requestEmailCode
    )(to.value, token ? { platform: "web", token } : undefined);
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
    setTarget(to);
    setCode("");
    setResendIn(result.resendAfter);
    setStep("code");
  }

  async function sendCode() {
    if (busy) return;
    // the field's own text backs up the state when a fill never reached it
    const written = typed || field.current?.value || "";
    // a resend goes to the address the code step names, never to a re-read field
    const resolved =
      step === "code" && target
        ? ({ ok: true, ...target } as const)
        : resolveIdentifier(written, { region: browserRegion(), phoneEnabled });
    if (!resolved.ok) {
      setError(null);
      setProblem(resolved.problem);
      return;
    }
    setProblem(null);
    if (written !== typed) setTyped(written);
    targetRef.current = { kind: resolved.kind, value: resolved.value };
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
      target?.value ?? "",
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
    void (step === "identifier" ? sendCode() : submitCode());
  }

  function problemCopy(problem: IdentifierProblem): string {
    if (problem === "email") return t("Enter a valid email address.");
    if (problem === "phone") {
      return t("Enter your number with its country code, starting with +.");
    }
    return t("Enter an email or a phone number.");
  }

  const shownProblem =
    problem &&
    !resolveIdentifier(typed, { region: browserRegion(), phoneEnabled }).ok
      ? problem
      : null;
  const shownError = shownProblem ? problemCopy(shownProblem) : error;

  function onType(value: string) {
    setTyped(value);
    setError(null);
  }

  const fieldLabel = phoneEnabled
    ? t("Email or phone number")
    : t("Email address");

  return (
    <form
      onSubmit={onSubmit}
      noValidate
      className={clsx("flex flex-col items-stretch gap-3", className)}
    >
      {step === "identifier" ? (
        <Input
          type="text"
          autoComplete="username"
          inputMode="email"
          autoCapitalize="none"
          autoCorrect="off"
          spellCheck={false}
          data-kind={kind}
          aria-label={fieldLabel}
          placeholder={fieldLabel}
          ref={field}
          value={typed}
          onChange={(e) => onType(e.target.value)}
          readOnly={busy}
          invalid={!!shownError}
        />
      ) : (
        <>
          <p className="text-center text-caption text-text-2">
            {phone
              ? t("We texted a six-digit code to")
              : t("We sent a six-digit code to")}{" "}
            <span className="font-semibold text-text">{target?.value}</span>.
          </p>
          <Input
            inputMode="numeric"
            autoComplete="one-time-code"
            aria-label={t("Six-digit code")}
            placeholder="123456"
            maxLength={6}
            invalid={!!shownError}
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

      {/* the message has its place whether or not it is shown, so the form never jumps */}
      <div className="min-h-4">
        {shownError ? (
          <p role="alert" className="text-center text-caption text-error">
            {shownError}
          </p>
        ) : null}
      </div>

      <Button type="submit" loading={busy} className="w-full">
        {step === "identifier" ? t("Continue") : t("Sign In")}
      </Button>

      {step === "code" ? (
        <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1 text-micro">
          <Pressable
            type="button"
            onClick={() => {
              setStep("identifier");
              setTarget(null);
              setCode("");
              setError(null);
              setProblem(null);
            }}
            className="cursor-pointer text-link underline underline-offset-2 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent-start"
          >
            {phone ? t("Use a Different Number") : t("Use a Different Email")}
          </Pressable>
          <Pressable
            type="button"
            onClick={() => void sendCode()}
            disabled={busy || resendIn > 0}
            className="cursor-pointer text-link underline underline-offset-2 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent-start disabled:cursor-not-allowed disabled:opacity-40"
          >
            {resendIn > 0
              ? t("Send a New Code ({resendIn}s)", { resendIn: resendIn })
              : t("Send a New Code")}
          </Pressable>
        </div>
      ) : null}
    </form>
  );
}
