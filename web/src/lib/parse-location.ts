// "Lagos, Nigeria" typed as one line: the country is the last part when it names a country the API knows.
import type { Country } from "@/models/entities/reference";
import { regionName } from "@/models/entities/reference";
import { searchKey } from "@/lib/search-options";

export interface ParsedLocation {
  city: string;
  state: string;
  country: string;
}

/** The profile location a free-text place names, or null when its last part is not a known country. */
export function parseLocation(
  text: string,
  countries: readonly Country[] | null | undefined,
): ParsedLocation | null {
  const parts = text
    .split(",")
    .map((part) => part.trim())
    .filter(Boolean);
  if (parts.length < 2 || !countries) return null;
  const last = searchKey(parts[parts.length - 1]);
  const match = countries.find(
    (c) => searchKey(c.code) === last || searchKey(regionName(c.code)) === last,
  );
  if (!match) return null;
  const city = parts[0];
  const state = parts.length > 2 ? parts[1] : city;
  return { city, state, country: match.code.toUpperCase() };
}
