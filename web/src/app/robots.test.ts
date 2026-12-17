import { afterEach, describe, expect, it, vi } from "vitest";

const headerStore: Record<string, string | null> = {
  host: null,
  "x-forwarded-host": null,
};
vi.mock("next/headers", () => ({
  headers: async () => ({ get: (name: string) => headerStore[name] ?? null }),
}));

import robots from "./robots";
import routes from "@/lib/seo-routes.json";

const LIVE_HOST = "apparule.cuesoft.io";
const REFUSED = { userAgent: "*", disallow: "/" };

function ask(headers: Partial<Record<string, string>>) {
  headerStore.host = headers.host ?? null;
  headerStore["x-forwarded-host"] = headers["x-forwarded-host"] ?? null;
}

afterEach(() => vi.unstubAllEnvs());

describe("robots.txt on the open-source edition is decided by the host that asked", () => {
  it("invites crawling of the public surface on the live host and names its sitemap", async () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    ask({ host: LIVE_HOST });
    const r = await robots();
    expect(r.rules).toEqual([
      {
        userAgent: "*",
        allow: "/",
        disallow: routes.private,
      },
    ]);
    expect(r.sitemap).toBe("https://apparule.cuesoft.io/sitemap.xml");
  });

  it("prefers the forwarded host over the container Host, takes the first of a chain and ignores a default port", async () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    for (const h of [
      { host: "localhost:8080", "x-forwarded-host": LIVE_HOST },
      { "x-forwarded-host": `${LIVE_HOST}:443, proxy.internal` },
      { host: "Apparule.Cuesoft.io" },
    ]) {
      ask(h);
      expect((await robots()).sitemap).toBeTruthy();
    }
  });

  it("refuses crawlers on staging and previews", async () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    for (const h of [
      { "x-forwarded-host": "apparule--preview.hosted.app" },
      { host: "localhost:3000" },
      { host: "apparule.com" },
    ]) {
      ask(h);
      const r = await robots();
      expect(r.rules, JSON.stringify(h)).toEqual(REFUSED);
      expect(r.sitemap).toBeUndefined();
    }
  });

  it("fails open when no host can be resolved", async () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    ask({});
    expect((await robots()).sitemap).toBeTruthy();
  });

  it("follows NEXT_PUBLIC_SITE_URL for a self-hosted deployment", async () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    vi.stubEnv("NEXT_PUBLIC_SITE_URL", "https://atelier.example");
    ask({ host: "atelier.example" });
    expect((await robots()).sitemap).toBe(
      "https://atelier.example/sitemap.xml",
    );
    ask({ host: LIVE_HOST });
    expect((await robots()).rules).toEqual(REFUSED);
  });
});

describe("robots.txt on the commercial edition (apparule.com is live; it no longer waits for the App Store link)", () => {
  it("invites crawling of the public surface on apparule.com and fences the app", async () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    for (const h of [
      { host: "apparule.com" },
      { host: "internal:8080", "x-forwarded-host": "apparule.com" },
      {},
    ]) {
      ask(h);
      const r = await robots();
      expect(r.rules).toEqual([
        { userAgent: "*", allow: "/", disallow: routes.private },
      ]);
      expect(r.sitemap).toBe("https://apparule.com/sitemap.xml");
    }
    for (const fenced of ["/dashboard", "/api", "/signin", "/auth", "/press"])
      expect(routes.private).toContain(fenced);
    for (const open of [...routes.public.static, ...routes.public.dynamic]) {
      const root = "/" + open.split("/")[1];
      if (open === "/") continue;
      expect(routes.private).not.toContain(root);
    }
  });

  it("refuses every crawler on staging, previews and localhost", async () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    for (const h of [
      { host: "staging.apparule.com" },
      { "x-forwarded-host": "apparule--preview.hosted.app" },
      { host: "localhost:3000" },
    ]) {
      ask(h);
      const r = await robots();
      expect(r.rules).toEqual(REFUSED);
      expect(r.sitemap).toBeUndefined();
    }
  });
});
