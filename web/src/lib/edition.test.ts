import { afterEach, describe, expect, it, vi } from "vitest";
import { isOpenSourceEdition, OPEN_SOURCE } from "./edition";

afterEach(() => vi.unstubAllEnvs());

describe("isOpenSourceEdition", () => {
  it("is true only for NEXT_PUBLIC_EDITION=open-source", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", OPEN_SOURCE);
    expect(OPEN_SOURCE).toBe("open-source");
    expect(isOpenSourceEdition()).toBe(true);
  });

  it("is commercial when the setting is unset", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", undefined);
    expect(isOpenSourceEdition()).toBe(false);
  });

  it("is commercial when the setting is empty or any other value", () => {
    for (const value of ["", "commercial", "Open-Source", "open_source", "1"]) {
      vi.stubEnv("NEXT_PUBLIC_EDITION", value);
      expect(isOpenSourceEdition(), value).toBe(false);
    }
  });
});
