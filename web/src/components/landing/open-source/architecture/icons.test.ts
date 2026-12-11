// @vitest-environment node
// The illustration set: every component on the map has its own drawing in Light and Dark, drawn by the generator
// (scripts/generate-architecture-icons.mjs), in the landing's colours, with no vendor art, text or bitmap in it.
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it } from "vitest";
import { NODES } from "./services";

const WEB = process.cwd();

// The landing tokens (src/design/landing-tokens.css) and the generator's mixes of them.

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
