// @vitest-environment node
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

const WEB_ROOT = join(__dirname, "..", "..");
const REGIONAL_VCPU_ALLOWANCE = 20;
const CAP = 10;

function maxInstances(text: string): number | undefined {
  const match =
    /^runConfig:[^\S\n]*\n(?:[^\S\n]+.*\n)*?[^\S\n]+maxInstances:[^\S\n]*(\d+)[^\S\n]*$/m.exec(
      text,
    );
  return match ? Number(match[1]) : undefined;
}

const files = readdirSync(WEB_ROOT).filter((name) =>
  /^apphosting(\.[a-z0-9-]+)?\.yaml$/.test(name),
);

describe("App Hosting scaling", () => {
  it("has a base apphosting.yaml beside the app", () => {
    expect(files).toContain("apphosting.yaml");
  });

  it.each(files)(
    "%s caps runConfig.maxInstances below the regional CPU allowance",
    (name) => {
      const cap = maxInstances(readFileSync(join(WEB_ROOT, name), "utf8"));
      expect(cap).toBeDefined();
      expect(cap).toBeGreaterThan(0);
      expect(cap).toBeLessThanOrEqual(CAP);
      expect(cap).toBeLessThan(REGIONAL_VCPU_ALLOWANCE);
    },
  );
});
