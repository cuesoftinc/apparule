// One origin per deployment: the edition picks it, NEXT_PUBLIC_SITE_URL overrides it.
import { afterEach, describe, expect, it, vi } from "vitest";
import {
  COMMERCIAL_URL,
  OPEN_SOURCE_URL,
  absoluteUrl,
  isSiteLive,
  siteHost,
  siteUrl,
} from "./site";

afterEach(() => vi.unstubAllEnvs());

describe("siteUrl", () => {
  it("is apparule.cuesoft.io on the open-source edition", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    expect(siteUrl()).toBe(OPEN_SOURCE_URL);
    expect(siteUrl()).toBe("https://apparule.cuesoft.io");
  });

  it("is apparule.com on the commercial edition", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    expect(siteUrl()).toBe(COMMERCIAL_URL);
    expect(siteUrl()).toBe("https://apparule.com");
  });

  it("is overridden by NEXT_PUBLIC_SITE_URL, reduced to its origin", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    vi.stubEnv("NEXT_PUBLIC_SITE_URL", " https://atelier.example/some/path/ ");
    expect(siteUrl()).toBe("https://atelier.example");
    expect(siteHost()).toBe("atelier.example");
  });

  it("ignores an empty override and refuses one that is not an http(s) url", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    vi.stubEnv("NEXT_PUBLIC_SITE_URL", "");
    expect(siteUrl()).toBe(OPEN_SOURCE_URL);
    vi.stubEnv("NEXT_PUBLIC_SITE_URL", "ftp://atelier.example");
    expect(() => siteUrl()).toThrow(/http\(s\)/);
    vi.stubEnv("NEXT_PUBLIC_SITE_URL", "not a url");
    expect(() => siteUrl()).toThrow();
  });
});

describe("absoluteUrl", () => {
  it("is the origin for the root and the origin plus the path otherwise", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    expect(absoluteUrl()).toBe("https://apparule.cuesoft.io");
    expect(absoluteUrl("/")).toBe("https://apparule.cuesoft.io");
    expect(absoluteUrl("/p/abc")).toBe("https://apparule.cuesoft.io/p/abc");
  });
});

describe("isSiteLive", () => {
  it("is true on the open-source edition and false on the commercial one until launch", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    expect(isSiteLive()).toBe(true);
    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    expect(isSiteLive()).toBe(false);
  });
});
