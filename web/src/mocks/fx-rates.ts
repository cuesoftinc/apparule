// TEST_MODE stand-in for GET /fx-rates: the indicative naira rates of the
// API's ad_fx_rate table (migrations 0053 and 0069), the base at 1.
export const MOCK_FX_RATES = {
  base: "NGN",
  rates: [
    ["NGN", 1],
    ["USD", 1500],
    ["GBP", 1650],
    ["EUR", 1400],
    ["GHS", 140],
    ["KES", 12],
    ["ZAR", 87],
    ["XOF", 2.66],
    ["AED", 422],
    ["KRW", 1.12],
    ["JPY", 10.3],
  ].map(([currency, perUnit]) => ({
    currency: currency as string,
    per_unit: perUnit as number,
    as_of: "2026-12-07T00:00:00Z",
  })),
};
