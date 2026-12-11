// Whether the body step (R118) is still to be shown to the account that just
// answered the age step: kept for the tab, so a reload goes on to the app and
// the question stays one for Settings.
import { useSyncExternalStore } from "react";

const KEY = "apparule.body-step";
const EVENT = "apparule:body-step";

function read(): string | null {
  try {
    return window.sessionStorage.getItem(KEY);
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

export function clearBodyStepPending() {
  try {
    window.sessionStorage.removeItem(KEY);
  } catch {
    return;
  }
  window.dispatchEvent(new Event(EVENT));
}

function subscribe(onChange: () => void) {
  window.addEventListener(EVENT, onChange);
  return () => window.removeEventListener(EVENT, onChange);
}

/** True while the body step is owed to this account. */
export function useBodyStepPending(accountId: string | undefined): boolean {
  const marked = useSyncExternalStore(subscribe, read, () => null);
  return Boolean(accountId) && marked === accountId;
}
