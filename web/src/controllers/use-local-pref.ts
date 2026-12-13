"use client";

// A browser-stored preference read through useSyncExternalStore: the server
// snapshot is the fallback, so nothing hydrates differently.
import { useCallback, useSyncExternalStore } from "react";

const EVENT = "apparule:pref";

function subscribe(listener: () => void): () => void {
  window.addEventListener("storage", listener);
  window.addEventListener(EVENT, listener);
  return () => {
    window.removeEventListener("storage", listener);
    window.removeEventListener(EVENT, listener);
  };
}

export function readPref(key: string): string | null {
  try {
    return window.localStorage.getItem(key);
  } catch {
    return null;
  }
}

export function writePref(key: string, value: string | null): void {
  try {
    if (value === null) window.localStorage.removeItem(key);
    else window.localStorage.setItem(key, value);
  } catch {
    // storage blocked: the choice lasts until the page closes
  }
  window.dispatchEvent(new Event(EVENT));
}

/** The stored string (null when unset); `set(null)` clears it. */
export function useLocalPref(
  key: string,
): [string | null, (v: string | null) => void] {
  const value = useSyncExternalStore(
    subscribe,
    () => readPref(key),
    () => null,
  );
  const set = useCallback((next: string | null) => writePref(key, next), [key]);
  return [value, set];
}
