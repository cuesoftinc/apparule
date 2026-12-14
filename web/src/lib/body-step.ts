// Whether the body step (R118) is still owed to an adult account: until the
// API says the step ended (`body_step_done`: a body chosen or the step
// skipped; an older API says only `body_chosen`), or it ended in this tab. Answering the age step marks it at once, before the account is
// read again.
import { useSyncExternalStore } from "react";
import type { Account } from "@/models/entities/account";

const KEY = "apparule.body-step";
const ENDED_KEY = "apparule.body-step-ended";
const EVENT = "apparule:body-step";

function read(key: string): string | null {
  try {
    return window.sessionStorage.getItem(key);
  } catch {
    return null;
  }
}

export function markBodyStepPending(accountId: string) {
  try {
    window.sessionStorage.setItem(KEY, accountId);
  } catch {
    return;
  }
  window.dispatchEvent(new Event(EVENT));
}

/** Ends the step for this account in this tab. */
export function clearBodyStepPending(accountId: string) {
  try {
    window.sessionStorage.removeItem(KEY);
    window.sessionStorage.setItem(ENDED_KEY, accountId);
  } catch {
    return;
  }
  window.dispatchEvent(new Event(EVENT));
}

function subscribe(onChange: () => void) {
  window.addEventListener(EVENT, onChange);
  return () => window.removeEventListener(EVENT, onChange);
}

const marked = () => read(KEY);
const ended = () => read(ENDED_KEY);
const none = () => null;

/** True while the body step is owed to this account. */
export function useBodyStepPending(
  account:
    | Pick<Account, "id" | "age_band" | "body_chosen" | "body_step_done">
    | null
    | undefined,
): boolean {
  const mark = useSyncExternalStore(subscribe, marked, none);
  const over = useSyncExternalStore(subscribe, ended, none);
  if (!account || over === account.id) return false;
  return (
    mark === account.id ||
    (account.age_band === "18_plus" &&
      account.body_chosen === false &&
      account.body_step_done !== true)
  );
}
