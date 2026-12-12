"use client";

// The viewer's currency (C72), or null when none is known: the currency
// GET /countries names for the browser's region, as the app reads the
// phone's region. Nothing is assumed, and a null shows each price in its own
// currency only.
import { useCountries } from "@/controllers/use-countries";
import { browserRegion } from "@/lib/region";
import { currencyOfCountry } from "@/models/entities/reference";

export function useViewerCurrency(enabled = true): string | null {
  return currencyOfCountry(useCountries(enabled), browserRegion());
}
