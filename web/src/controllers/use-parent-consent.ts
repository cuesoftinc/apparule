"use client";

// Parent consent (api.md parent consent): the age step's answer, a new link
// from Settings, and the parent or guardian's page behind the emailed link.
import { useCallback, useEffect, useState } from "react";
import { ApiError } from "@/lib/api";
import type { Account, ParentConsentLink } from "@/models";
import { accountRepo } from "@/models/repositories/account-repo";

/** A refusal in the words the screen shows. */
export function parentEmailError(error: unknown): string {
  if (error instanceof ApiError) {
    if (error.code === "parent_email_own") {
      return "Use your parent or guardian's email, not your own.";
    }
    if (error.code === "parent_consent_declined") {
      return "Only the parent or guardian who declined can be asked again. To ask someone else, contact support.";
    }
    if (
      error.code === "rate_limited" &&
      error.details?.reason === "parent_consent_daily_limit"
    ) {
      return "Too many links sent today. Try again tomorrow.";
    }
    if (error.code === "rate_limited") {
      return "Wait a few minutes before sending another link.";
    }
    if (
      error.code === "validation_failed" ||
      error.code === "parent_email_required"
    ) {
      return "Enter a valid email address.";
    }
    if (error.code === "email_unavailable") {
      return "We couldn't send the email. Try again.";
    }
  }
  return "Something went wrong. Try again.";
}

/** The age step: 18 or older, or 13 to 17 with the parent's address. */
export function useAgeStep(onDone: (account: Account) => void | Promise<void>) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<{
    message: string;
    field: boolean;
  } | null>(null);
  const submit = useCallback(
    async (band: "13_17" | "18_plus", parentEmail?: string) => {
      setBusy(true);
      setError(null);
      try {
        await onDone(await accountRepo.setAgeBand(band, parentEmail));
      } catch (e) {
        setError({
          message: parentEmailError(e),
          field: e instanceof ApiError && isAddressRefusal(e.code),
        });
      } finally {
        setBusy(false);
      }
    },
    [onDone],
  );
  return {
    submit,
    busy,
    /** A refusal of the address itself, shown on the field. */
    fieldError: error?.field ? error.message : null,
    /** Any other failure, shown under the form. */
    formError: error && !error.field ? error.message : null,
    clearError: () => setError(null),
  };
}

function isAddressRefusal(code: string): boolean {
  return (
    code === "parent_email_own" ||
    code === "validation_failed" ||
    code === "parent_email_required"
  );
}

/** Settings: email a new approval link. */
export function useParentConsentResend(onSent: (account: Account) => void) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const send = useCallback(
    async (parentEmail: string) => {
      setBusy(true);
      setError(null);
      try {
        onSent(await accountRepo.sendParentConsent(parentEmail));
        return true;
      } catch (e) {
        setError(parentEmailError(e));
        return false;
      } finally {
        setBusy(false);
      }
    },
    [onSent],
  );
  return { send, busy, error, clearError: () => setError(null) };
}

export type ConsentPageState =
  | { kind: "loading" }
  | { kind: "ready"; link: ParentConsentLink }
  | { kind: "invalid" }
  | { kind: "self" }
  | { kind: "failed" };

/** The parent or guardian's page: read the link, then answer it once. */
export function useParentConsentLink(token: string) {
  const [page, setPage] = useState<ConsentPageState>({ kind: "loading" });
  const [deciding, setDeciding] = useState<"approve" | "decline" | null>(null);
  const [error, setError] = useState<string | null>(null);

  const read = useCallback(
    () =>
      accountRepo
        .parentConsentLink(token)
        .then(
          (link): ConsentPageState => ({ kind: "ready", link }),
          stateOfFailure,
        ),
    [token],
  );

  useEffect(() => {
    let live = true;
    void read().then((next) => {
      if (live) setPage(next);
    });
    return () => {
      live = false;
    };
  }, [read]);

  /** Read the link again (Try Again, or after it was answered elsewhere). */
  const load = useCallback(async () => {
    setPage({ kind: "loading" });
    setPage(await read());
  }, [read]);

  const decide = useCallback(
    async (decision: "approve" | "decline") => {
      setDeciding(decision);
      setError(null);
      try {
        const link = await accountRepo.decideParentConsent(token, decision);
        setPage({ kind: "ready", link });
      } catch (e) {
        if (
          e instanceof ApiError &&
          [
            "consent_already_decided",
            "consent_link_expired",
            "consent_link_replaced",
          ].includes(e.code)
        ) {
          await load();
        } else if (
          e instanceof ApiError &&
          (e.status === 404 || e.status === 403)
        ) {
          setPage(stateOfFailure(e));
        } else {
          setError("Your answer was not saved. Try again.");
        }
      } finally {
        setDeciding(null);
      }
    },
    [token, load],
  );

  return { page, deciding, error, decide, reload: load };
}

function stateOfFailure(e: unknown): ConsentPageState {
  if (e instanceof ApiError && e.status === 404) return { kind: "invalid" };
  if (e instanceof ApiError && e.details?.reason === "consent_self") {
    return { kind: "self" };
  }
  return { kind: "failed" };
}
