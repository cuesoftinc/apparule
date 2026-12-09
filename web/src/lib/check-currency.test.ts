// @vitest-environment node
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it } from "vitest";

const SCRIPT = join(process.cwd(), "scripts/check-currency.mjs");
const ROOTS = ["src", "e2e", "public", "dev-assets", "scripts"];
const roots: string[] = [];

function makeRoot(files: Record<string, string>, except: string[] = []) {
  const root = mkdtempSync(join(tmpdir(), "check-currency-"));
  roots.push(root);
  for (const dir of ROOTS.filter((d) => !except.includes(d))) {
    mkdirSync(join(root, dir));
    writeFileSync(join(root, dir, "ok.txt"), "nothing to see");
  }
  for (const [path, text] of Object.entries(files)) {
    mkdirSync(join(root, path, ".."), { recursive: true });
    writeFileSync(join(root, path), text);
  }
  return root;
}

function check(root: string) {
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

const run = (source: string, file = "src/sample.tsx") =>
  check(makeRoot({ [file]: source }));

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
    ["iso-code-display-prop", '<Field unit="NGN" />'],
    ["iso-code-display-prop", 'const f = { label: "GBP" };'],
    ["code-interpolation", "const a = `${currency} ${n}`;"],
    ["code-interpolation", "const a = `${amount} ${currency}`;"],
    ["code-interpolation", "const a = `${order.price} ${order.currency}`;"],
    ["code-interpolation", "<span>{order.currency} {amount}</span>"],
    ["code-interpolation", "<span>{price}{currency}</span>"],
    [
      "code-interpolation",
      "<span>{entry.currency} {entry.amount_cents}</span>",
    ],
    ["currency-display-code", 'const f = { currencyDisplay: "code" };'],
    ["intl-currency-style", 'const f = { style: "currency", currency: c };'],
    ["letter-n-price", 'const a = "N4,100";'],
    ["letter-n-price", 'const a = "from N25k";'],
    ["spaced-symbol", 'const a = "£ 85";'],
    ["spaced-symbol", 'const a = "$ 85";'],
  ])("fails on %s: %s", (rule, source) => {
    const result = run(source);
    expect(result.code).toBe(3);
    expect(result.out).toContain(`[${rule}]`);
  });

  it.each([
    ["a markdown bullet", "* Pay GBP 85 now", "src/notes.md"],
    ["a markdown dash bullet", "- Pay GBP 85 now", "src/notes.md"],
    ["a markdown heading", "# Pay N4,100", "src/notes.md"],
    ["a markdown sub heading", "## From 45,000 NGN", "e2e/notes.md"],
    ["a yaml value", "price: GBP 85", "scripts/x.yml"],
    [
      "code after a block comment",
      "/* x\n GBP 85 */\nconst a = 1;\nconst b = 'USD 4';",
      "src/a.ts",
    ],
  ])("fails on %s", (_name, source, file) => {
    const result = run(source, file);
    expect(result.code).toBe(3);
  });

  it("fails on a bare code on its own line (JSX text)", () => {
    const result = run("<span>\n  NGN\n</span>");
    expect(result.code).toBe(3);
  });

  it("skips the generated folder", () => {
    const root = makeRoot({
      "src/sample.tsx": 'const a = "₦45,000";',
      "src/generated/openapi.ts": 'const a = "GBP 85";',
    });
    expect(check(root).out).toContain("0 findings");
  });

  it("passes symbols, data fields, comments and hex", () => {
    const result = run(
      [
        'const a = "₦45,000";',
        'const b = { currency: "NGN" };',
        'const c = "£85 · $85 · €120 · US$85";',
        "// 45,000 NGN in a comment",
        "/* 45,000 NGN in a block",
        "   GBP 85 */",
        'const d = "#N1";',
        'const e = "Under ₦25k";',
        'formatMoney(amount, "GBP");',
        "<span>{formatMoney(order.amount, order.currency)}</span>",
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

  it.each(ROOTS)("fails when it reads 0 files in %s", (dir) => {
    const result = check(makeRoot({}, [dir]));
    expect(result.code).toBe(1);
    expect(result.out).toContain(`read 0 files in ${dir}`);
  });
});
