// C68: the unit starts from the region, then remembers the last pick.
import { beforeEach, describe, expect, it } from "vitest";
import { act, renderHook } from "@testing-library/react";
import { regionUnit, useHeightUnit } from "./use-height-unit";

beforeEach(() => window.localStorage.clear());

describe("regionUnit", () => {
  it("is imperial for the US, Liberia and Myanmar and metric elsewhere", () => {
    expect(regionUnit("en-US")).toBe("imperial");
    expect(regionUnit("en-LR")).toBe("imperial");
    expect(regionUnit("my-MM")).toBe("imperial");
    expect(regionUnit("en-NG")).toBe("metric");
    expect(regionUnit("en-GB")).toBe("metric");
    expect(regionUnit("fr")).toBe("metric");
    expect(regionUnit(undefined)).toBe("metric");
  });
});

describe("useHeightUnit", () => {
  it("remembers the pick under the vault's key", () => {
    const { result } = renderHook(() => useHeightUnit());
    act(() => result.current[1]("imperial"));
    expect(result.current[0]).toBe("imperial");
    expect(window.localStorage.getItem("apparule.unit_system")).toBe(
      "imperial",
    );
    act(() => result.current[1]("metric"));
    expect(result.current[0]).toBe("metric");
  });

  it("reads a stored choice over the region", () => {
    window.localStorage.setItem("apparule.unit_system", "imperial");
    const { result } = renderHook(() => useHeightUnit());
    expect(result.current[0]).toBe("imperial");
  });
});
