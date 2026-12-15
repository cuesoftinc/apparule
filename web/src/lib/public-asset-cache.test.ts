import { describe, expect, it } from "vitest";
import config, { hashedPublicAssetRules } from "../../next.config";
import HASHES from "./public-asset-hashes.json";
import { publicAsset } from "./public-asset";

type Rule = {
  source: string;
  has?: { key: string; value?: string }[];
  headers: { key: string; value: string }[];
};
const immutable = (r: Rule) =>
  r.headers.some(
    (h) => h.key === "Cache-Control" && h.value.includes("immutable"),
  );
const hashes: Record<string, string> = HASHES;

describe("hashed public assets", () => {
  it("are cached a year as immutable in a production build, one exact rule per file", async () => {
    const rules = (await config("phase-production-build").headers!()) as Rule[];
    const cached = rules.filter(immutable);
    expect(cached).toEqual(hashedPublicAssetRules(HASHES));
    expect(cached.length).toBe(Object.keys(HASHES).length);
  });

  it("never reach a route, an API path or a wildcard", async () => {
    const rules = (await config("phase-production-build").headers!()) as Rule[];
    for (const r of rules.filter(immutable)) {
      expect(r.source, r.source).not.toMatch(/[:*(]/);
      expect(r.source).not.toMatch(/^\/(api|dashboard|_next)\b/);
      expect(r.has?.[0]?.value, r.source).toBe(hashes[r.source]);
    }
  });

  it("match the URL publicAsset gives every file", () => {
    for (const rule of hashedPublicAssetRules(HASHES)) {
      const url = new URL(publicAsset(rule.source), "https://x");
      expect(url.pathname).toBe(rule.source);
      expect(url.searchParams.get("v")).toBe(rule.has[0].value);
    }
  });
});
