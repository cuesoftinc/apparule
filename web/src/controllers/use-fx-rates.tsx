"use client";

// The API's exchange rates (GET /fx-rates), read once for the dashboard. Null
// until they are read, or when they cannot be: then no price is converted and
// each shows in its own currency, and Discover offers no price band (C72).
import {
  createContext,
  useContext,
  useEffect,
  useState,
  type ReactNode,
} from "react";
import type { FxTable } from "@/models/entities/fx";
import { fxRepo } from "@/models/repositories/fx-repo";

const FxRatesContext = createContext<FxTable | null>(null);

export function FxRatesProvider({
  children,
  initial,
}: {
  children: ReactNode;
  /** A known table (tests, pictures); without it the provider asks the API. */
  initial?: FxTable | null;
}) {
  const [rates, setRates] = useState<FxTable | null>(initial ?? null);
  useEffect(() => {
    if (initial !== undefined) return;
    let alive = true;
    fxRepo.rates().then(
      (table) => alive && setRates(table),
      () => undefined,
    );
    return () => {
      alive = false;
    };
  }, [initial]);
  return (
    <FxRatesContext.Provider value={rates}>{children}</FxRatesContext.Provider>
  );
}

/** The API's rates, or null while unknown. */
export function useFxRates(): FxTable | null {
  return useContext(FxRatesContext);
}
