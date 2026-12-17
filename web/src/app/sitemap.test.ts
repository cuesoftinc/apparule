import { afterEach, describe, expect, it, vi } from "vitest";
import sitemap from "./sitemap";

const index = vi.hoisted(() => ({
  get: vi.fn(async () => ({
    profiles: [{ key: "ada", at: "2026-12-01T00:00:00Z" }],
    posts: [
      { key: "p1", kind: "image", at: "2026-12-02T00:00:00Z" },
      { key: "r1", kind: "reel", at: "2026-12-03T00:00:00Z" },
    ],
    events: [{ key: "e1", at: "2026-12-04T00:00:00Z" }],
  })),
}));
vi.mock("@/models/repositories/public-index-repo", () => ({
  publicIndexRepo: index,
}));

afterEach(() => vi.unstubAllEnvs());

describe("sitemap.xml", () => {
  it("lists the API reference once and every other page in all five languages on the open-source host", async () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    const urls = (await sitemap()).map(({ url }) => url);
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

  it("names every language and x-default on each language's entry", async () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    const entries = await sitemap();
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

  it("keeps the app shell and sign-in out and dates no static entry", async () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    for (const entry of await sitemap()) {
      expect(new URL(entry.url).pathname).not.toMatch(
        /^\/(dashboard|signin|api)(\/|$)/,
      );
      expect(entry.lastModified).toBeUndefined();
    }
  });

  it("lists every public profile, look, Reel and event on apparule.com, dated, and none on the open-source host", async () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    const urls = (await sitemap()).map(({ url }) => url);
    for (const url of [
      "https://apparule.com/u/ada",
      "https://apparule.com/p/p1",
      "https://apparule.com/p/r1",
      "https://apparule.com/e/e1",
    ])
      expect(urls).toContain(url);
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    const own = (await sitemap()).map(({ url }) => url);
    expect(own.some((url) => /\/(u|p|e)\//.test(url))).toBe(false);
  });

  it("still lists the static pages when the API has no index to give", async () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    index.get.mockResolvedValueOnce({ profiles: [], posts: [], events: [] });
    expect((await sitemap()).length).toBe(1 + 5 * 5);
  });

  it("follows NEXT_PUBLIC_SITE_URL", async () => {
    vi.stubEnv("NEXT_PUBLIC_SITE_URL", "https://atelier.example");
    expect((await sitemap())[0].url).toBe("https://atelier.example");
  });
});
