import { afterEach, describe, expect, it, vi } from "vitest";
import sitemap from "./sitemap";

afterEach(() => vi.unstubAllEnvs());

describe("sitemap.xml", () => {
  it("lists the API reference once and every other page in all five languages on the open-source host", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    const urls = sitemap().map(({ url }) => url);
    expect(urls).toHaveLength(1 + 5 * 5);
    expect(urls.filter((url) => url.includes("/docs/api"))).toEqual([
      "https://apparule.cuesoft.io/docs/api",
    ]);
    expect(urls.slice(0, 5)).toEqual([
      "https://apparule.cuesoft.io",
      "https://apparule.cuesoft.io/?lang=fr",
      "https://apparule.cuesoft.io/?lang=pt",
      "https://apparule.cuesoft.io/?lang=sw",
      "https://apparule.cuesoft.io/?lang=ar",
    ]);
    expect(urls).toContain("https://apparule.cuesoft.io/privacy?lang=ar");
    expect(urls).toContain("https://apparule.cuesoft.io/child-safety");
  });

  it("names every language and x-default on each language's entry", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    const entries = sitemap();
    const privacy = entries.filter(({ url }) => url.includes("/privacy"));
    expect(privacy).toHaveLength(5);
    for (const entry of privacy) {
      expect(entry.alternates?.languages).toEqual({
        en: "https://apparule.com/privacy",
        fr: "https://apparule.com/privacy?lang=fr",
        pt: "https://apparule.com/privacy?lang=pt",
        sw: "https://apparule.com/privacy?lang=sw",
        ar: "https://apparule.com/privacy?lang=ar",
        "x-default": "https://apparule.com/privacy",
      });
    }
    expect(JSON.stringify(entries)).not.toContain("cuesoft.io");
  });

  it("keeps the app shell and sign-in out and dates no entry", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    for (const entry of sitemap()) {
      expect(new URL(entry.url).pathname).not.toMatch(
        /^\/(dashboard|signin|api)(\/|$)/,
      );
      expect(entry.lastModified).toBeUndefined();
    }
  });

  it("follows NEXT_PUBLIC_SITE_URL", () => {
    vi.stubEnv("NEXT_PUBLIC_SITE_URL", "https://atelier.example");
    expect(sitemap()[0].url).toBe("https://atelier.example");
  });
});
