// @vitest-environment node
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

const WEB_ROOT = join(__dirname, "..", "..");
const BASE = "apphosting.yaml";
const REGIONAL_VCPU_PER_SERVICE = 20;
const REGIONAL_MIB_PER_SERVICE = 40 * 1024;
const DEFAULT_CPU = 1;
const DEFAULT_MIB = 512;
const SCALING_KEYS = ["cpu", "memoryMiB", "maxInstances", "minInstances"];

type RunConfig = Record<string, string>;

/** The top-level scalars of a block-style runConfig; any form this cannot read throws, so it fails instead of passing. */
function readRunConfig(text: string, name: string): RunConfig {
  const lines = text.split("\n");
  const starts = lines.flatMap((line, i) =>
    /^runConfig\s*:/.test(line) ? [i] : [],
  );
  if (starts.length === 0) return {};
  if (starts.length > 1)
    throw new Error(`${name}: runConfig is declared ${starts.length} times`);
  const start = starts[0];
  if (!/^runConfig:[^\S\n]*(#.*)?$/.test(lines[start])) {
    throw new Error(
      `${name}: runConfig must be a block mapping, one key per line`,
    );
  }
  const config: RunConfig = {};
  let indent: number | undefined;
  for (const line of lines.slice(start + 1)) {
    if (/^\s*(#.*)?$/.test(line)) continue;
    const depth = line.length - line.trimStart().length;
    if (depth === 0) break;
    indent ??= depth;
    if (depth > indent) continue;
    if (depth < indent)
      throw new Error(
        `${name}: runConfig line "${line.trim()}" is not aligned`,
      );
    const match =
      /^\s+([A-Za-z]+):[^\S\n]*(?:(['"]?)([^'"\s#{}[\]]+)\2)?[^\S\n]*(#.*)?$/.exec(
        line,
      );
    if (!match)
      throw new Error(`${name}: cannot read runConfig line "${line.trim()}"`);
    const [, key, , value] = match;
    if (key in config)
      throw new Error(`${name}: runConfig.${key} is declared twice`);
    if (SCALING_KEYS.includes(key) && !/^\d+(\.\d+)?$/.test(value ?? "")) {
      throw new Error(`${name}: runConfig.${key} must be a number`);
    }
    if (value !== undefined) config[key] = value;
  }
  return config;
}

const files = readdirSync(WEB_ROOT).filter((name) =>
  /^apphosting(\.[a-z0-9-]+)?\.yaml$/.test(name),
);
const read = (name: string) =>
  readRunConfig(readFileSync(join(WEB_ROOT, name), "utf8"), name);

describe("App Hosting scaling", () => {
  it("has a base apphosting.yaml beside the app", () => {
    expect(files).toContain(BASE);
  });

  it.each(files)("%s sets its own maxInstances cap", (name) => {
    const instances = Number(read(name).maxInstances);
    expect(Number.isInteger(instances) && instances > 0).toBe(true);
  });

  it.each(files)(
    "%s merged over the base asks Cloud Run for no more than the region admits",
    (name) => {
      const config =
        name === BASE ? read(BASE) : { ...read(BASE), ...read(name) };
      const instances = Number(config.maxInstances);
      const cpu = Number(config.cpu ?? DEFAULT_CPU);
      const mib = Number(config.memoryMiB ?? DEFAULT_MIB);
      expect(config.minInstances ?? "0").toBe("0");
      expect(instances * cpu).toBeLessThanOrEqual(REGIONAL_VCPU_PER_SERVICE);
      expect(instances * mib).toBeLessThanOrEqual(REGIONAL_MIB_PER_SERVICE);
    },
  );
});

describe("readRunConfig", () => {
  it("reads block scalars, quoted or commented", () => {
    expect(
      readRunConfig("runConfig:\n  maxInstances: 20 # cap\n  cpu: '1'\n", "t"),
    ).toEqual({
      maxInstances: "20",
      cpu: "1",
    });
  });

  it("returns nothing for a file with no runConfig", () => {
    expect(readRunConfig("env:\n  - variable: A\n    value: b\n", "t")).toEqual(
      {},
    );
  });

  it("skips nested blocks under runConfig", () => {
    expect(
      readRunConfig(
        "runConfig:\n  vpcAccess:\n    egress: ALL_TRAFFIC\n  maxInstances: 5\n",
        "t",
      ),
    ).toEqual({
      maxInstances: "5",
    });
  });

  it.each([
    ["flow style", "runConfig: {maxInstances: 100}\n"],
    ["a flow value", "runConfig:\n  maxInstances: {a: 1}\n"],
    ["a non-numeric cap", "runConfig:\n  maxInstances: lots\n"],
    ["a duplicate key", "runConfig:\n  maxInstances: 5\n  maxInstances: 50\n"],
    [
      "a second runConfig",
      "runConfig:\n  maxInstances: 5\nrunConfig:\n  maxInstances: 50\n",
    ],
  ])("fails on %s", (_, text) => {
    expect(() => readRunConfig(text, "t")).toThrow();
  });
});
