"use client";

// Every country the API knows (GET /countries), read once per page load and
// shared by every screen. A failed read is never kept: it is asked again
// after a pause while a screen still needs it, and on the next mount.
import { useEffect, useState } from "react";
import type { Country } from "@/models/entities/reference";
import { referenceRepo } from "@/models/repositories/reference-repo";

let cached: Country[] | null = null;
let pending: Promise<Country[]> | null = null;

function read(): Promise<Country[]> {
  pending ??= referenceRepo.countries().then(
    (list) => {
      cached = list;
      return list;
    },
    (error: unknown) => {
      pending = null;
      throw error;
    },
  );
  return pending;
}

/** The longest pause between two reads of a failing list. */
const MAX_PAUSE_MS = 30_000;

/** The API's countries, or null until they are read; `enabled` false (a signed-out visitor, the list is for signed-in callers) never asks. */
export function useCountries(enabled = true): Country[] | null {
  const [countries, setCountries] = useState<Country[] | null>(cached);
  useEffect(() => {
    if (countries || !enabled) return;
    let alive = true;
    let timer: ReturnType<typeof setTimeout> | undefined;
    const attempt = (pause: number) => {
      read().then(
        (list) => alive && setCountries(list),
        () => {
          if (!alive) return;
          timer = setTimeout(
            () => attempt(Math.min(pause * 2, MAX_PAUSE_MS)),
            pause,
          );
        },
      );
    };
    attempt(1_000);
    return () => {
      alive = false;
      clearTimeout(timer);
    };
  }, [countries, enabled]);
  return countries;
}

/** Test seam: forget the list read so far. */
export function resetCountriesForTest() {
  cached = null;
  pending = null;
}
