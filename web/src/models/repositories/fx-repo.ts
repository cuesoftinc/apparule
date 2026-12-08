// Exchange-rate repository — GET /api/v1/fx-rates.
import { apiFetch } from "@/lib/api";
import { readFxTable, type FxTable } from "../entities/fx";

export const fxRepo = {
  /** The API's indicative rates, the base currency at 1. */
  rates: async (): Promise<FxTable> =>
    readFxTable(await apiFetch<unknown>("/v1/fx-rates")),
};
