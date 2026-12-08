import { renderHook } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { Country } from "@/models/entities/reference";

const state = vi.hoisted(() => ({
  countries: null as Country[] | null,
  region: null as string | null,
}));
vi.mock("@/controllers/use-countries", () => ({
  useCountries: () => state.countries,
}));
vi.mock("@/lib/region", () => ({ browserRegion: () => state.region }));

import { useViewerCurrency } from "./use-viewer-currency";

const COUNTRIES: Country[] = [
  { code: "AR", name: "Argentina", currency: "ARS" },
  { code: "BG", name: "Bulgaria", currency: "BGN" },
  { code: "AQ", name: "Antarctica", currency: "" },
];

function read() {
  return renderHook(() => useViewerCurrency()).result.current;
}

describe("useViewerCurrency (C72)", () => {
  afterEach(() => {
    state.countries = null;
    state.region = null;
  });

  it("is the currency GET /countries names for the browser's region", () => {
    state.countries = COUNTRIES;
    state.region = "AR";
    expect(read()).toBe("ARS");
    state.region = "BG";
    expect(read()).toBe("BGN");
  });

  it("assumes none before the countries load", () => {
    state.region = "AR";
    expect(read()).toBeNull();
  });

  it("assumes none for a region with no currency or no region", () => {
    state.countries = COUNTRIES;
    state.region = "AQ";
    expect(read()).toBeNull();
    state.region = "ZZ";
    expect(read()).toBeNull();
    state.region = null;
    expect(read()).toBeNull();
  });
});
