// Reference repository — GET /api/v1/countries (api.md §2.12).
import { apiFetch } from "@/lib/api";
import type { Country } from "../entities/reference";

export const referenceRepo = {
  /** Every country the API knows, by name, with its currency. */
  countries: async (): Promise<Country[]> =>
    (await apiFetch<{ items: Country[] }>("/v1/countries")).items,
};
