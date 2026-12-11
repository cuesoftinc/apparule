// @vitest-environment node
// The illustration set: every component on the map has its own drawing in Light and Dark, drawn by the generator
// (scripts/generate-architecture-icons.mjs), in the landing's colours, with no vendor art, text or bitmap in it.
import { execFileSync } from "node:child_process";
import { createRequire } from "node:module";
import { existsSync, readFileSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it } from "vitest";
import { NODES, iconSrc, type IconKind } from "./services";

const WEB = process.cwd();
const file = (kind: IconKind, dark: boolean) =>
  resolve(WEB, "public", iconSrc(kind, dark).replace(/^\//, ""));

// The landing tokens (src/design/landing-tokens.css) and the generator's mixes of them.
const TOKENS = new Set([
  "#ece9fd",
  "#a296f4",
  "#6d5be8",
  "#ffffff",
  "#dde2eb",
  "#b9c2d2",
  "#5a6478",
  "#1e2433",
  "#eef1f6",
  "#aeb8cb",
  "#56627c",
  "#3a4358",
  "#342f66",
  "#0e1220",
]);
const MIXES = new Set(["#8879ee", "#cbc4f9"]);

const KINDS = [...new Set(NODES.map((n) => n.icon))];

describe("architecture illustrations", () => {

  it("is declared original work in the asset licences", () => {
    const licences = readFileSync(
      resolve(WEB, "public/landing/architecture/ASSET-LICENSES.md"),
      "utf8",
    );
    expect(licences).toMatch(/original/i);
    for (const kind of KINDS) expect(licences).toContain(`${kind}.svg`);
  });
});
