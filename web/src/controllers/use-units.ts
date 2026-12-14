"use client";

// C68: one unit choice for every height and measurement in the vault: ft in
// or cm. It starts from the region, then remembers the last pick. The height
// the next capture starts from is remembered the same way (changing it never
// rewrites a saved session).
import { useEffect, useMemo } from "react";
import {
  HEIGHT_MAX_CM,
  HEIGHT_MIN_CM,
  systemForLocale,
  type UnitSystem,
} from "@/lib/height";
import { accountRepo } from "@/models/repositories/account-repo";
import { readPref, useLocalPref, writePref } from "./use-local-pref";

const SYSTEM_KEY = "apparule.unit_system";
const HEIGHT_KEY = "apparule.height_cm";

let accountSync: Promise<void> | null = null;

/**
 * The account holds the pick: a saved unit replaces the browser's copy, and a
 * pick made before it was saved goes up once. Runs once per page load. It
 * asks as a probe, so a visitor with no session gets no failed request.
 */
function syncWithAccount(): Promise<void> {
  accountSync ??= Promise.resolve()
    .then(() => accountRepo.restore())
    .then((account) => {
      const saved = account.measurement_unit;
      if (saved === "cm" || saved === "in") {
        writePref(SYSTEM_KEY, saved === "cm" ? "metric" : "imperial");
        return;
      }
      const local = readPref(SYSTEM_KEY);
      if (local === "metric" || local === "imperial") {
        return Promise.resolve(
          accountRepo.updateMe({
            measurement_unit: local === "metric" ? "cm" : "in",
          }),
        ).then(() => undefined);
      }
    })
    .catch(() => undefined);
  return accountSync;
}

export function useUnits() {
  const [stored, setStored] = useLocalPref(SYSTEM_KEY);
  const [storedHeight, setStoredHeight] = useLocalPref(HEIGHT_KEY);

  useEffect(() => {
    void syncWithAccount();
  }, []);

  const system: UnitSystem = useMemo(() => {
    if (stored === "imperial" || stored === "metric") return stored;
    return systemForLocale(
      typeof navigator === "undefined" ? undefined : navigator.language,
    );
  }, [stored]);

  const heightCm = useMemo(() => {
    const n = storedHeight === null ? NaN : Number(storedHeight);
    return Number.isFinite(n) && n >= HEIGHT_MIN_CM && n <= HEIGHT_MAX_CM
      ? n
      : null;
  }, [storedHeight]);

  return {
    system,
    setSystem: (next: UnitSystem) => {
      setStored(next);
      // The pick also lives on the account, so every export is written in it.
      void Promise.resolve()
        .then(() =>
          accountRepo.updateMe({
            measurement_unit: next === "metric" ? "cm" : "in",
          }),
        )
        .catch(() => undefined);
    },
    heightCm,
    setHeightCm: (cm: number) => setStoredHeight(String(cm)),
  };
}
