// @vitest-environment node
// check:ui-standard fails the build on each UI-standard violation: the script
// runs over a scratch tree that holds one violation per case.
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { afterAll, describe, expect, it } from "vitest";

const SCRIPT = join(__dirname, "../../../scripts/check-ui-standard.mjs");
const scratch = mkdtempSync(join(tmpdir(), "ui-standard-"));
afterAll(() => rmSync(scratch, { recursive: true, force: true }));

function run(files: Record<string, string>): { code: number; out: string } {
  const dir = mkdtempSync(join(scratch, "case-"));
  mkdirSync(join(dir, "src"), { recursive: true });
  for (const [path, body] of Object.entries(files)) {
    mkdirSync(dirname(join(dir, path)), { recursive: true });
    writeFileSync(join(dir, path), body);
  }
  try {
    const out = execFileSync(process.execPath, [SCRIPT, dir], {
      encoding: "utf8",
      stdio: "pipe",
    });
    return { code: 0, out };
  } catch (error) {
    const failure = error as { status: number; stderr: string; stdout: string };
    return { code: failure.status, out: failure.stderr + failure.stdout };
  }
}

const IMPORTS =
  'import { Button, IconButton } from "@/components/ui/Button";\n';
const page = (body: string, extra = "") =>
  ({
    "src/components/Screen.tsx": `${IMPORTS}${extra}export const Screen = () => (${body});\n`,
  }) as Record<string, string>;

describe("check:ui-standard", () => {
  it("passes a clean tree and prints its count", () => {
    const result = run(
      page(
        '<ButtonGroup><Button>Save</Button><Button kind="secondary">Cancel</Button></ButtonGroup>',
      ),
    );
    expect(result.code).toBe(0);
    expect(result.out).toMatch(/read 1 files/);
  });

  it("exits 1 when it read nothing", () => {
    expect(run({}).code).toBe(1);
  });

  it.each([
    ["raw-element", "<button>Go</button>"],
    ["raw-element", '<input type="text" />'],
    ["raw-element", "<select><option /></select>"],
    ["raw-element", "<textarea />"],
    ["off-token", '<p className="text-[15px]">x</p>'],
    ["off-token", '<p className="rounded-[20px]">x</p>'],
    ["off-token", '<p className="p-[7px]">x</p>'],
    ["off-token", '<p className="bg-[#fff]">x</p>'],
    ["mixed-input", '<input className="border-0 border-b" />'],
    ["mixed-input", '<Select variant="line" />'],
    [
      "two-primaries",
      "<ButtonGroup><Button>A</Button><Button>B</Button></ButtonGroup>",
    ],
    [
      "stacked-buttons",
      '<div className="flex flex-col gap-2"><Button>A</Button><Button kind="secondary">B</Button></div>',
    ],
    ["button-size", '<Button className="h-12">A</Button>'],
    ["button-size", '<IconButton className="size-14">A</IconButton>'],
    [
      "button-size",
      '<ButtonGroup><Button size="sm">A</Button><Button kind="secondary">B</Button></ButtonGroup>',
    ],
    [
      "lookalike",
      '<Pressable className="h-10 rounded-card bg-accent px-4 text-on-accent">A</Pressable>',
    ],
    [
      "lookalike",
      '<Link className="inline-flex h-10 rounded-card px-4 font-bold">A</Link>',
    ],
  ])("fails with %s on %s", (rule, body) => {
    const result = run(page(body));
    expect(result.code).toBe(3);
    expect(result.out).toContain(rule);
  });

  it("allows the raw element inside its standard part only", () => {
    const part = run({
      "src/components/ui/Pressable.tsx":
        "export const Pressable = () => <button type='button' />;\n",
    });
    expect(part.code).toBe(0);
    const stray = run({
      "src/components/ui/Card.tsx":
        "export const Card = () => <button type='button' />;\n",
    });
    expect(stray.code).toBe(3);
  });

  it("fails on one component exported from two files", () => {
    const result = run({
      "src/components/a/Tile.tsx": "export function Tile() { return null; }\n",
      "src/components/b/Tile.tsx": "export function Tile() { return null; }\n",
    });
    expect(result.code).toBe(3);
    expect(result.out).toContain("duplicate");
  });
});
