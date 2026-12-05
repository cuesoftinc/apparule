// @vitest-environment node
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it } from "vitest";

const SCRIPT = join(process.cwd(), "scripts/check-currency.mjs");
const roots: string[] = [];

function run(source: string | null) {
  const root = mkdtempSync(join(tmpdir(), "check-currency-"));
  roots.push(root);
  mkdirSync(join(root, "src"));
  if (source !== null) writeFileSync(join(root, "src/sample.tsx"), source);
  try {
    const stdout = execFileSync("node", [SCRIPT, "--root", root], {
      encoding: "utf8",
      stdio: ["ignore", "pipe", "pipe"],
    });
    return { code: 0, out: stdout };
  } catch (error) {
    const e = error as { status: number; stderr: string; stdout: string };
    return { code: e.status, out: `${e.stdout}${e.stderr}` };
  }
}

afterEach(() => {
  for (const root of roots.splice(0)) rmSync(root, { recursive: true });
});

describe("check:currency (C60)", () => {
  it.each([
    ["iso-code-price", 'const a = "GBP 85";'],
    ["iso-code-price", 'const a = "45,000 NGN";'],
    ["iso-code-price", "const a = `USD ${amount}`;"],
    ["iso-code-text", "<span>NGN</span>"],
    ["iso-code-text", 'const a = "Pay in NGN";'],
    ["code-interpolation", "const a = `${currency} ${n}`;"],
    ["letter-n-price", 'const a = "N4,100";'],
    ["letter-n-price", 'const a = "from N25k";'],
    ["spaced-symbol", 'const a = "£ 85";'],
    ["spaced-symbol", 'const a = "$ 85";'],
  ])("fails on %s: %s", (rule, source) => {
    const result = run(source);
    expect(result.code).toBe(3);
    expect(result.out).toContain(`[${rule}]`);
  });

  it("fails on a bare code on its own line (JSX text)", () => {
    const result = run("<span>\n  NGN\n</span>");
    expect(result.code).toBe(3);
  });

  it("skips the generated folder", () => {
    const root = mkdtempSync(join(tmpdir(), "check-currency-"));
    roots.push(root);
    mkdirSync(join(root, "src/generated"), { recursive: true });
    writeFileSync(join(root, "src/sample.tsx"), 'const a = "₦45,000";');
    writeFileSync(
      join(root, "src/generated/openapi.ts"),
      'const a = "GBP 85";',
    );
    const stdout = execFileSync("node", [SCRIPT, "--root", root], {
      encoding: "utf8",
    });
    expect(stdout).toContain("0 findings");
  });

  it("passes symbols, data fields, comments and hex", () => {
    const result = run(
      [
        'const a = "₦45,000";',
        'const b = { currency: "NGN" };',
        'const c = "£85 · $85 · €120 · US$85";',
        "// 45,000 NGN in a comment",
        'const d = "#N1";',
        'const e = "Under ₦25k";',
      ].join("\n"),
    );
    expect(result.code).toBe(0);
    expect(result.out).toContain("0 findings");
  });

  it("fails when it reads nothing", () => {
    const root = mkdtempSync(join(tmpdir(), "check-currency-"));
    roots.push(root);
    try {
      execFileSync("node", [SCRIPT, "--root", root], { stdio: "pipe" });
      throw new Error("expected a non-zero exit");
    } catch (error) {
      expect((error as { status: number }).status).toBe(1);
    }
  });
});
