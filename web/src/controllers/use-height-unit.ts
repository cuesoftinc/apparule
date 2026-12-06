"use client";

// C68: the ft in or cm choice shared by every height field. It starts from
// the phone region (metric except US, Liberia and Myanmar), then remembers
// the last pick under the key and event the vault's units hook reads.
import { useCallback, useSyncExternalStore } from "react";

export type HeightUnit = "imperial" | "metric";

const KEY = "apparule.unit_system";
const EVENT = "apparule:pref";

function subscribe(listener: () => void): () => void {
  window.addEventListener("storage", listener);
  window.addEventListener(EVENT, listener);
  return () => {
    window.removeEventListener("storage", listener);
    window.removeEventListener(EVENT, listener);
  };
}

function read(): string | null {
  try {
    return window.localStorage.getItem(KEY);
  } catch {
    return null;
  }
}

export function regionUnit(locale: string | undefined): HeightUnit {
  const region = locale?.split("-")[1]?.toUpperCase();
  return region === "US" || region === "LR" || region === "MM"
    ? "imperial"
    : "metric";
}

export function useHeightUnit(): [HeightUnit, (next: HeightUnit) => void] {
  const stored = useSyncExternalStore(subscribe, read, () => null);
  const unit: HeightUnit =
    stored === "imperial" || stored === "metric"
      ? stored
      : regionUnit(
          typeof navigator === "undefined" ? undefined : navigator.language,
        );
  const set = useCallback((next: HeightUnit) => {
    try {
      window.localStorage.setItem(KEY, next);
    } catch {
      // storage blocked: the choice lasts until the page closes
    }
    window.dispatchEvent(new Event(EVENT));
  }, []);
  return [unit, set];
}
