// The root layout keeps every route static. Reading cookies() or headers() there
// would render the landing, the public pages and every dashboard shell on each
// request (a measured build prerenders them all), so the language stays on the
// client: localeInitScript sets <html lang dir> before first paint from the
// visitor's pick, else the browser's languages, and the provider loads the
// catalog. Only a route that must answer in the request's language, such as
// /signin, reads it through getT.
import { readFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { describe, expect, it } from "vitest";

const SRC = resolve(__dirname, "..");
const read = (path: string) => readFileSync(join(SRC, path), "utf8");

describe("the root layout and the language provider", () => {
  it.each(["app/layout.tsx", "i18n/I18nProvider.tsx", "i18n/config.ts"])(
    "%s does not read the request",
    (path) => {
      const source = read(path);
      expect(source).not.toMatch(/next\/headers/);
      expect(source).not.toMatch(/\b(cookies|headers)\(\)/);
      expect(source).not.toMatch(
        /export const dynamic\s*=\s*["']force-dynamic/,
      );
    },
  );

  it("sets the language and its direction before first paint", () => {
    const layout = read("app/layout.tsx");
    expect(layout).toContain("localeInitScript");
    expect(layout).toContain("suppressHydrationWarning");
  });
});

describe("the Smart App Banner", () => {
  it("offers the iOS app on the commercial site and not on the open-source edition", async () => {
    const { vi } = await import("vitest");
    const { generateMetadata } = await import("./layout");
    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    expect(generateMetadata().itunes).toEqual({ appId: "6844109334" });
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    expect(generateMetadata().itunes).toBeUndefined();
    vi.unstubAllEnvs();
  });
});
