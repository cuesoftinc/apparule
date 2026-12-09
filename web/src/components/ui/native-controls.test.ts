// @vitest-environment node
// The boundary gate fails the build on any native select, datalist, option,
// date/time or search input: the script runs over a scratch tree that holds
// one of each.
import { execFileSync } from "node:child_process";
import { cpSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterAll, describe, expect, it } from "vitest";

const ROOT = join(__dirname, "../../..");
const scratch = mkdtempSync(join(tmpdir(), "boundaries-"));
afterAll(() => rmSync(scratch, { recursive: true, force: true }));

function run(source: string | null): { code: number; out: string } {
  const dir = mkdtempSync(join(scratch, "case-"));
  mkdirSync(join(dir, "scripts"));
  mkdirSync(join(dir, "src"));
  cpSync(
    join(ROOT, "scripts/check-boundaries.mjs"),
    join(dir, "scripts/check-boundaries.mjs"),
  );
  writeFileSync(
    join(dir, "package.json"),
    JSON.stringify({ name: "apparule", type: "module" }),
  );
  writeFileSync(
    join(dir, "src/Part.tsx"),
    source ?? "export const Part = () => <div />;\n",
  );
  try {
    const out = execFileSync(
      process.execPath,
      [join(dir, "scripts/check-boundaries.mjs")],
      { encoding: "utf8", stdio: "pipe" },
    );
    return { code: 0, out };
  } catch (error) {
    const failure = error as { status: number; stderr: string };
    return { code: failure.status, out: failure.stderr };
  }
}

describe("check:boundaries native controls", () => {
  it("passes a tree without them and reads the file it was given", () => {
    const result = run(null);
    expect(result.code).toBe(0);
    expect(result.out).toMatch(/clean \(1 files/);
  });

  it.each([
    ["select", "export const A = () => <select><option /></select>;\n"],
    ["datalist", "export const A = () => <datalist id='x' />;\n"],
    ["option", "export const A = () => <option value='a'>A</option>;\n"],
    ["date input", 'export const A = () => <input type="date" />;\n'],
    ["time input", "export const A = () => <input type='time' />;\n"],
    [
      "datetime-local input",
      'export const A = () => <input\n  type="datetime-local"\n />;\n',
    ],
    ["month input", 'export const A = () => <input type={"month"} />;\n'],
    ["week input", 'export const A = () => <input type="week" />;\n'],
    ["search input", 'export const A = () => <input type="search" />;\n'],
    [
      "created select",
      'export const A = () => document.createElement("select");\n',
    ],
  ])("fails on a native %s", (_name, source) => {
    const result = run(source);
    expect(result.code).toBe(1);
    expect(result.out).toContain("[native-control]");
  });

  it("leaves the designed parts and text inputs alone", () => {
    const result = run(
      'export const A = () => <><OptionRow /><option.icon size={24} /><input type="text" enterKeyHint="search" /></>;\n',
    );
    expect(result.code).toBe(0);
  });
});
