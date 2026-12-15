import { describe, expect, it } from "vitest";
import config, { HASHED_PUBLIC_ASSET } from "../../next.config";
import HASHES from "./public-asset-hashes.json";
import { publicAsset } from "./public-asset";

describe("hashed public assets", () => {
  it("are cached a year as immutable in a production build", async () => {
    const rules = await config("phase-production-build").headers!();
    expect(rules).toContainEqual(HASHED_PUBLIC_ASSET);
    expect(HASHED_PUBLIC_ASSET.headers[0].value).toContain("immutable");
  });

  it("match the rule for every file publicAsset versions", () => {
    const pattern = new RegExp(`^${HASHED_PUBLIC_ASSET.has[0].value}$`);
    const paths = Object.keys(HASHES);
    expect(paths.length).toBeGreaterThan(0);
    for (const path of paths) {
      const v = new URL(publicAsset(path), "https://x").searchParams.get("v");
      expect(v, path).toMatch(pattern);
    }
  });
});
