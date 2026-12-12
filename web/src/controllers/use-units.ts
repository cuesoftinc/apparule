"use client";

// C68: one unit choice for every height and measurement in the vault: ft in
// or cm. It starts from the region, then remembers the last pick. The height
// the next capture starts from is remembered the same way (changing it never
// rewrites a saved session).
import { useMemo } from "react";
import {
  HEIGHT_MAX_CM,
  HEIGHT_MIN_CM,
  systemForLocale,
  type UnitSystem,
} from "@/lib/height";
import { accountRepo } from "@/models/repositories/account-repo";
import { useLocalPref } from "./use-local-pref";

const SYSTEM_KEY = "apparule.unit_system";
const HEIGHT_KEY = "apparule.height_cm";

export function useUnits() {
  const [stored, setStored] = useLocalPref(SYSTEM_KEY);
  const [storedHeight, setStoredHeight] = useLocalPref(HEIGHT_KEY);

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
      void accountRepo
        .updateMe({ measurement_unit: next === "metric" ? "cm" : "in" })
        .catch(() => undefined);
    },
    heightCm,
    setHeightCm: (cm: number) => setStoredHeight(String(cm)),
  };
}
