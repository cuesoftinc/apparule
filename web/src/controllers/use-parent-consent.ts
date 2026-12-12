"use client";

// Parent consent (api.md parent consent): the age step's answer, a new link
// from Settings, and the parent or guardian's page behind the emailed link.
import { useCallback, useEffect, useRef, useState } from "react";
import { ApiError } from "@/lib/api";
import type {
  Account,
  AgeAnswer,
  ConsentDecision,
  Notification,
  ParentConsentLink,
} from "@/models";
import { PARENT_CONSENT_NOTICES } from "@/models/entities/notification";
import { accountRepo } from "@/models/repositories/account-repo";
import { notificationsRepo } from "@/models/repositories/notifications-repo";
import { N_, tNow } from "@/i18n/marker";

/** A refusal in the words the screen shows. */
export function parentEmailError(error: unknown): string {
  if (error instanceof ApiError) {
    if (error.code === "parent_email_own") {
      return tNow("Use your parent or guardian's email, not your own.");
    }
    if (error.code === "parent_consent_declined") {
      return tNow(
        "Only the parent or guardian who declined can be asked again. To ask someone else, contact support.",
      );
    }
    if (
      error.code === "rate_limited" &&
      error.details?.reason === "parent_consent_daily_limit"
    ) {
      return tNow("Too many links sent today. Try again tomorrow.");
    }
    if (error.code === "rate_limited") {
      return tNow("Wait a few minutes before sending another link.");
    }
    if (isNameRefusal(error)) {
      return tNow(
        /letters/i.test(error.message) ? NAME_CHARS_RULE : NAME_LENGTH_RULE,
      );
    }
    if (
      error.code === "validation_failed" ||
      error.code === "parent_email_required"
    ) {
      return tNow("Enter a valid email address.");
    }
    if (error.code === "email_unavailable") {
      return tNow("We couldn't send the email. Try again.");
    }
  }
  return tNow("Something went wrong. Try again.");
}

export const NAME_LENGTH_RULE = N_(
  "Enter your parent or guardian's name (2 to 80 characters).",
);
export const NAME_CHARS_RULE = N_(
  "Use letters, spaces, apostrophes and hyphens in your parent or guardian's name.",
);

/**
 * What is wrong with a parent or guardian's name, as the API checks it: 2 to
 * 80 characters once trimmed, made of letters, spaces, apostrophes and
 * hyphens, with a dot only after a non-letter ("J. Smith", never "a.b").
 */
export function parentNameProblem(name: string): string | null {
  const text = name.trim();
  const length = [...text].length;
  if (length < 2 || length > 80) return NAME_LENGTH_RULE;
  let prev = "";
  for (const ch of text) {
    const ok =
      /[\p{L}\p{M} '’-]/u.test(ch) || (ch === "." && !/\p{L}/u.test(prev));
    if (!ok || (prev === "." && /\p{L}/u.test(ch))) return NAME_CHARS_RULE;
    prev = ch;
  }
  return null;
}

/** The API refused the name (its message names it, or details.field does). */
function isNameRefusal(error: ApiError): boolean {
  return (
    error.code === "parent_name_required" ||
    (error.code === "validation_failed" &&
      (error.details?.field === "parent_name" || /name/i.test(error.message)))
  );
}

/**
 * The age step: 18 or older, 13 to 17 with the parent or guardian's name and
 * address, or under 13, which the API refuses (422 under_13) and stores
 * nothing; `refused` then shows the refusal.
 */
export function useAgeStep(onDone: (account: Account) => void | Promise<void>) {
  const [busy, setBusy] = useState(false);
  const [refused, setRefused] = useState(false);
  const [error, setError] = useState<{
    message: string;
    field: "email" | "name" | null;
  } | null>(null);
  const submit = useCallback(
    async (band: AgeAnswer, parent?: { name: string; email: string }) => {
      setBusy(true);
      setError(null);
      try {
        await onDone(await accountRepo.setAgeBand(band, parent));
      } catch (e) {
        if (e instanceof ApiError && e.code === "under_13") {
          setRefused(true);
          return;
        }
        setError({
          message: parentEmailError(e),
          field:
            e instanceof ApiError
              ? isNameRefusal(e)
                ? "name"
                : isAddressRefusal(e.code)
                  ? "email"
                  : null
              : null,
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
    /** The API refused an under-13 answer. */
    refused,
    clearRefusal: () => setRefused(false),
    /** A refusal of the address itself, shown on the field. */
    fieldError: error?.field === "email" ? error.message : null,
    /** A refusal of the name, shown on its field. */
    nameError: error?.field === "name" ? error.message : null,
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
    async (parent: { name: string; email: string }) => {
      setBusy(true);
      setError(null);
      try {
        onSent(await accountRepo.sendParentConsent(parent));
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
  const [deciding, setDeciding] = useState<ConsentDecision | null>(null);
  const [error, setError] = useState<string | null>(null);

  const read = useCallback(
    (): Promise<ConsentPageState> =>
      token
        ? accountRepo
            .parentConsentLink(token)
            .then(
              (link): ConsentPageState => ({ kind: "ready", link }),
              stateOfFailure,
            )
        : Promise.resolve({ kind: "invalid" }),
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
    async (decision: ConsentDecision) => {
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
            "consent_not_approved",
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

/**
 * The parent approval notices (approved, declined, expired) for Parent
 * Approval, held or not: read on open and whenever the tab comes back to the
 * front. A notice newer than the ones already shown reads the account again
 * (onNew), so the state and the hold follow the parent's answer. Shown rows
 * are marked read, so the dot marks only what is new on this visit.
 */
export function useParentConsentNotices(onNew: () => void) {
  const [notices, setNotices] = useState<Notification[]>([]);
  const newest = useRef<string | null | undefined>(undefined);
  const onNewRef = useRef(onNew);
  useEffect(() => {
    onNewRef.current = onNew;
  }, [onNew]);

  const load = useCallback(
    () =>
      notificationsRepo.list().then(
        (page) => {
          const list = page.items
            .filter((n) => PARENT_CONSENT_NOTICES.includes(n.kind))
            .sort((a, b) => b.created_at.localeCompare(a.created_at));
          const top = list[0]?.id ?? null;
          if (newest.current !== undefined && top !== newest.current) {
            onNewRef.current();
          }
          newest.current = top;
          setNotices(list);
          const unread = list
            .filter((n) => n.read_at === null)
            .map((n) => n.id);
          if (unread.length > 0) {
            notificationsRepo.markRead(unread).catch(() => undefined);
          }
        },
        () => undefined,
      ),
    [],
  );

  useEffect(() => {
    void load();
    const onFront = () => {
      if (document.visibilityState === "visible") void load();
    };
    window.addEventListener("focus", onFront);
    document.addEventListener("visibilitychange", onFront);
    return () => {
      window.removeEventListener("focus", onFront);
      document.removeEventListener("visibilitychange", onFront);
    };
  }, [load]);

  return { notices, reload: load };
}
