// @vitest-environment node
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it } from "vitest";

const SCRIPT = join(process.cwd(), "scripts/check-account-contract.mjs");
const SPEC = readFileSync(
  join(process.cwd(), "..", "docs/api/openapi.yaml"),
  "utf8",
);
const ACCOUNT = readFileSync(
  join(process.cwd(), "src/models/entities/account.ts"),
  "utf8",
);
const dirs: string[] = [];

function run(spec: string, account: string) {
  const dir = mkdtempSync(join(tmpdir(), "check-account-"));
  dirs.push(dir);
  writeFileSync(join(dir, "spec.yaml"), spec);
  writeFileSync(join(dir, "account.ts"), account);
  try {
    const stdout = execFileSync(
      "node",
      [
        SCRIPT,
        "--spec",
        join(dir, "spec.yaml"),
        "--ts",
        join(dir, "account.ts"),
      ],
      { encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] },
    );
    return { code: 0, out: stdout };
  } catch (error) {
    const e = error as { status: number; stderr: string; stdout: string };
    return { code: e.status, out: `${e.stdout}${e.stderr}` };
  }
}

afterEach(() => {
  for (const dir of dirs.splice(0)) rmSync(dir, { recursive: true });
});

describe("check:account-contract", () => {
  it("passes on the repository files", () => {
    expect(run(SPEC, ACCOUNT).code).toBe(0);
  });

  it("fails when sign_in_method leaves the OpenAPI Account schema", () => {
    const spec = SPEC.split("\n")
      .filter((line) => !line.includes("sign_in_method:"))
      .join("\n");
    const result = run(spec, ACCOUNT);
    expect(result.code).toBe(3);
    expect(result.out).toContain("sign_in_method");
  });

  it("fails when sign_in_method leaves account.ts", () => {
    const account = ACCOUNT.split("\n")
      .filter((line) => !line.includes("sign_in_method?:"))
      .join("\n");
    expect(run(SPEC, account).code).toBe(3);
  });

  it("fails when the two value sets differ", () => {
    const account = ACCOUNT.replace('"google" | "apple" | "email"', '"google"');
    expect(run(SPEC, account).code).toBe(3);
  });
});
