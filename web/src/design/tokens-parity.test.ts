import { readFileSync } from "node:fs";
import path from "node:path";
import { describe, expect, it } from "vitest";

const root = path.resolve(__dirname, "../../..");
const json = JSON.parse(
  readFileSync(
    path.join(root, "mobile/flutter/design/tokens/apparule.tokens.json"),
    "utf8",
  ),
) as { color: Record<string, { light: string; dark: string }> };
const css = readFileSync(path.join(__dirname, "tokens.css"), "utf8");

// JSON colour token -> the hand-kept web variable that must carry the same value.
const MAP: Record<string, string> = {
  "bg-ground": "--ap-bg-ground",
  "bg-surface": "--ap-bg-elev",
  "bg-raised": "--ap-bg-raised",
  "line-hairline": "--ap-border",
  "line-strong": "--ap-line-strong",
  "text-primary": "--ap-text",
  "text-secondary": "--ap-text-2",
  "text-on-accent": "--ap-on-accent",
  "accent-default": "--ap-accent-start",
  "accent-pressed": "--ap-accent-pressed",
  "accent-tint": "--ap-accent-tint",
  "state-fits": "--ap-success",
  "state-fits-tint": "--ap-fits-tint",
  "state-tight": "--ap-warn",
  "state-tight-tint": "--ap-tight-tint",
  "state-danger": "--ap-error",
};

function block(selector: string): string {
  const start = css.indexOf(`${selector} {`);
  expect(start, `${selector} block in tokens.css`).toBeGreaterThanOrEqual(0);
  return css.slice(start, css.indexOf("\n}", start));
}

function read(scope: string, name: string): string | undefined {
  const m = new RegExp(`${name}:\\s*(#[0-9a-fA-F]{6,8})\\b`).exec(scope);
  return m?.[1]?.toLowerCase();
}

describe("web colours match the token JSON", () => {
  const entries = Object.entries(MAP);
  it("reads every mapped token", () => {
    expect(entries.length).toBeGreaterThan(10);
  });
  for (const mode of ["light", "dark"] as const) {
    const scope = block(mode === "light" ? ":root" : '[data-theme="dark"]');
    for (const [token, variable] of entries) {
      it(`${mode} ${token} = ${variable}`, () => {
        const expected = json.color[token]?.[mode]?.toLowerCase();
        expect(expected, `${token} in the JSON`).toBeDefined();
        expect(read(scope, variable), `${variable} in tokens.css`).toBe(
          expected,
        );
      });
    }
  }
});
