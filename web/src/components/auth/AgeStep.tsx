"use client";

// Age and Parent Consent (Figma iOS 68:810, iPad 1005:15638; the phone app's
// AgeConsentScreen): the last step of a first sign-in. 18 or older agrees to
// the terms alone; 13 to 17 gives a parent or guardian's address and ticks
// that they were asked (the 6 Nov ruling: Apparule is 13 and over, under 18
// with a parent's consent). The answer is PUT /me/age-band; the date of
// birth is never asked or sent (D72). Back signs out: an account cannot go
// on without an answer.
import { useEffect, useId, useState, type FormEvent } from "react";
import { useRouter } from "next/navigation";
import clsx from "clsx";
import { Check, ChevronLeft } from "lucide-react";
import { useAuth } from "@/auth/AuthContext";
import { looksLikeEmail } from "@/auth/email-code";
import { ApiError } from "@/lib/api";
import { accountRepo } from "@/models/repositories/account-repo";
import { Button } from "@/components/ui/Button";
import { Input } from "@/components/ui/Input";
import { Spinner } from "@/components/ui/Spinner";

type Band = "18_plus" | "13_17";

const CHOICES: { band: Band; title: string; detail: string }[] = [
  {
    band: "18_plus",
    title: "I am 18 or older",
    detail: "You agree to the terms for yourself.",
  },
  {
    band: "13_17",
    title: "I am 13 to 17",
    detail: "A parent or guardian must agree before you can use Apparule.",
  },
];

const ROW =
  "flex w-full cursor-pointer items-start gap-3 rounded-card px-3 py-3 text-left transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed disabled:cursor-not-allowed motion-reduce:transition-none";

export function AgeStep() {
  const router = useRouter();
  const { status, account, refreshAccount, signOut } = useAuth();
  const emailId = useId();
  const [band, setBand] = useState<Band | null>(null);
  const [parentEmail, setParentEmail] = useState("");
  const [askedParent, setAskedParent] = useState(false);
  const [formatError, setFormatError] = useState<string | null>(null);
  const [failure, setFailure] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  // as the gate reads it: only an explicit null is unanswered
  const answered = account !== null && account.age_band !== null;
  useEffect(() => {
    if (status === "signed_out") router.replace("/signin");
    else if (status === "signed_in" && answered) router.replace("/dashboard");
  }, [status, answered, router]);

  if (status !== "signed_in" || answered) {
    return (
      <div aria-busy="true" className="flex justify-center py-24">
        <Spinner size={28} kind="gradient" />
        <span className="sr-only">Loading…</span>
      </div>
    );
  }

  const teen = band === "13_17";
  const address = parentEmail.trim();
  const canSubmit =
    band === "18_plus" || (teen && address.length > 0 && askedParent);

  async function submit(event: FormEvent) {
    event.preventDefault();
    if (!band || !canSubmit || busy) return;
    if (teen && (address.length > 254 || !looksLikeEmail(address))) {
      setFormatError("Enter a valid email address.");
      return;
    }
    setFormatError(null);
    setFailure(null);
    setBusy(true);
    try {
      await accountRepo.setAgeBand(band);
      await refreshAccount();
      router.replace("/dashboard");
    } catch (reason) {
      setBusy(false);
      setFailure(
        reason instanceof ApiError && reason.code === "age_band_locked"
          ? reason.message
          : "Something went wrong signing you in. Try again.",
      );
    }
  }

  async function leave() {
    await signOut();
    router.replace("/signin");
  }

  return (
    <form
      onSubmit={submit}
      noValidate
      data-testid="age-step"
      className="flex flex-col gap-6"
    >
      <header className="relative flex min-h-10 items-center justify-center">
        <button
          type="button"
          aria-label="Back"
          onClick={() => void leave()}
          className="absolute -left-2 grid size-10 cursor-pointer place-items-center rounded-pill text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
        >
          <ChevronLeft size={24} aria-hidden />
        </button>
        <h1 className="font-display text-title font-semibold text-text">
          How Old Are You?
        </h1>
      </header>

      <div className="flex flex-col gap-1">
        <p className="text-caption text-text-2">Your Age</p>
        <p className="text-body-lg text-text-2">
          Apparule is for people 13 and over. Under 18s need a parent or
          guardian to agree.
        </p>
      </div>

      <div
        role="radiogroup"
        aria-label="Your age"
        className="-mx-3 flex flex-col"
      >
        {CHOICES.map((choice) => {
          const selected = band === choice.band;
          return (
            <button
              key={choice.band}
              type="button"
              role="radio"
              aria-checked={selected}
              disabled={busy}
              onClick={() => {
                setBand(choice.band);
                setFormatError(null);
              }}
              className={ROW}
            >
              <span
                aria-hidden
                className={clsx(
                  "mt-0.5 grid size-6 shrink-0 place-items-center rounded-pill border-[1.5px] transition-colors duration-120 ease-standard motion-reduce:transition-none",
                  selected ? "border-accent-start" : "border-line-strong",
                )}
              >
                <span
                  className={clsx(
                    "size-3 rounded-pill bg-accent-start transition-transform duration-120 ease-standard motion-reduce:transition-none",
                    selected ? "scale-100" : "scale-0",
                  )}
                />
              </span>
              <span className="flex min-w-0 flex-col gap-0.5">
                <span className="text-body-lg font-semibold text-text">
                  {choice.title}
                </span>
                <span className="text-caption text-text-2">
                  {choice.detail}
                </span>
              </span>
            </button>
          );
        })}
      </div>

      {teen ? (
        <div className="flex flex-col gap-4">
          <div className="flex flex-col gap-1.5">
            <label
              htmlFor={emailId}
              className="text-caption font-semibold text-text"
            >
              Parent or Guardian Email
            </label>
            <Input
              id={emailId}
              type="email"
              inputMode="email"
              autoComplete="email"
              placeholder="parent@example.com"
              value={parentEmail}
              error={formatError ?? undefined}
              disabled={busy}
              onChange={(e) => {
                setParentEmail(e.target.value);
                setFormatError(null);
              }}
            />
            <p className="text-caption text-text-2">
              We will email them a link to approve you.
            </p>
          </div>
          <button
            type="button"
            role="checkbox"
            aria-checked={askedParent}
            disabled={busy}
            onClick={() => setAskedParent((v) => !v)}
            className={clsx(ROW, "-mx-3 w-[calc(100%+1.5rem)] items-center")}
          >
            <span
              aria-hidden
              className={clsx(
                "grid size-5 shrink-0 place-items-center rounded-[6px] border transition-colors duration-120 ease-standard motion-reduce:transition-none",
                askedParent
                  ? "border-accent-start bg-accent-start text-on-accent"
                  : "border-line-strong bg-transparent",
              )}
            >
              {askedParent ? (
                <Check size={14} strokeWidth={3} aria-hidden />
              ) : null}
            </span>
            <span className="text-body-lg font-semibold text-text">
              I have asked my parent or guardian
            </span>
          </button>
        </div>
      ) : null}

      {failure ? (
        <p role="alert" className="text-center text-caption text-error">
          {failure}
        </p>
      ) : null}

      <Button
        type="submit"
        kind="gradient-primary"
        disabled={!canSubmit}
        loading={busy}
        className="w-full"
      >
        {teen ? "Send Consent Request" : "Continue"}
      </Button>
    </form>
  );
}
