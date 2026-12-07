// @vitest-environment node
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

const WEB_ROOT = join(__dirname, "..", "..");
const REGIONAL_VCPU_PER_SERVICE = 20;
const REGIONAL_MIB_PER_SERVICE = 40 * 1024;
const DEFAULT_CPU = 1;
const DEFAULT_MIB = 512;

function runConfigValue(text: string, key: string): string | undefined {
  const block =
    /^runConfig:[^\S\n]*\n((?:[^\S\n]+.*\n?)*)/m.exec(text)?.[1] ?? "";
  return new RegExp(`^[^\\S\\n]+${key}:[^\\S\\n]*['"]?([^'"\\s#]+)`, "m").exec(
    block,
  )?.[1];
}

const files = readdirSync(WEB_ROOT).filter((name) =>
  /^apphosting(\.[a-z0-9-]+)?\.yaml$/.test(name),
);

describe("App Hosting scaling", () => {
  it("has a base apphosting.yaml beside the app", () => {
    expect(files).toContain("apphosting.yaml");
  });

  it("sets a maxInstances cap in the base file", () => {
    const base = readFileSync(join(WEB_ROOT, "apphosting.yaml"), "utf8");
    expect(Number(runConfigValue(base, "maxInstances"))).toBeGreaterThan(0);
  });

  it.each(files)(
    "%s asks Cloud Run for no more than the region admits per service",
    (name) => {
      const text = readFileSync(join(WEB_ROOT, name), "utf8");
      const raw = runConfigValue(text, "maxInstances");
      if (raw === undefined) {
        expect(name).not.toBe("apphosting.yaml");
        return;
      }
      const instances = Number(raw);
      const cpu = Number(runConfigValue(text, "cpu") ?? DEFAULT_CPU);
      const memory = runConfigValue(text, "memoryMiB");
      const mib = memory === undefined ? DEFAULT_MIB : Number(memory);
      expect(Number.isInteger(instances) && instances > 0).toBe(true);
      expect(runConfigValue(text, "minInstances") ?? "0").toBe("0");
      expect(instances * cpu).toBeLessThanOrEqual(REGIONAL_VCPU_PER_SERVICE);
      expect(instances * mib).toBeLessThanOrEqual(REGIONAL_MIB_PER_SERVICE);
    },
  );
});
