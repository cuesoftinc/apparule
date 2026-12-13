// Exchange rates (GET /fx-rates): the price of one whole unit
// of each currency in the base currency, the base included at 1. Indicative
// until the daily exchange rate lands (C37); the web reads them, never keeps
// its own.

export interface FxTable {
  /** ISO 4217 of the currency every rate is priced in. */
  base: string;
  /** Base units per whole unit, by ISO 4217 code. */
  perUnit: Readonly<Record<string, number>>;
}

/** The API's `{base, rates: [{currency, per_unit}]}` as a table; unusable rows are left out. */
export function readFxTable(body: unknown): FxTable {
  const raw = (body ?? {}) as { base?: unknown; rates?: unknown };
  const perUnit: Record<string, number> = {};
  for (const row of Array.isArray(raw.rates) ? raw.rates : []) {
    const { currency, per_unit: rate } = (row ?? {}) as {
      currency?: unknown;
      per_unit?: unknown;
    };
    if (typeof currency === "string" && typeof rate === "number" && rate > 0) {
      perUnit[currency.toUpperCase()] = rate;
    }
  }
  return {
    base: typeof raw.base === "string" ? raw.base.toUpperCase() : "",
    perUnit,
  };
}
