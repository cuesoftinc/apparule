// The link cards are rendered by web/tools/og-card in the landing's own fonts and button, never drawn by hand: the committed image must be the one its manifest records.
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
import { describe, expect, it } from "vitest";
import { HERO } from "@/components/landing/landing-content";

const read = (path: string) => readFileSync(resolve(path));
const manifestOf = (name: string) =>
  JSON.parse(read(`tools/og-card/${name}.manifest.json`).toString()) as {
    image: string;
    generator: string;
    html: string;
  };

// The configs say their words are the landing HERO's: a HERO change must fail here, not leave a stale card.
describe.each([
  ["commercial", ["eyebrow", "headline", "sub"]],
  ["open-source", ["headline", "sub"]],
] as const)("the %s link card's words", (name, fields) => {
  it("are the landing HERO's", async () => {
    const card = (
      (await import(
        pathToFileURL(resolve(`tools/og-card/${name}.config.mjs`)).href
      )) as { default: Record<string, string> }
    ).default;
    const hero: Record<string, string> = {
      eyebrow: HERO.eyebrow,
      headline: HERO.headline,
      sub: HERO.lead,
    };
    for (const field of fields) {
      expect(card[field], `${name}.config.mjs ${field}`).toBe(hero[field]);
    }
  });
});

describe.each(["commercial", "open-source"])("the %s card config", (name) => {
  it("names the landing's round button, its lockup and a look photo that exists", async () => {
    const config = (await import(`../../tools/og-card/${name}.config.mjs`))
      .default as {
      cta: string;
      lockup: string;
      photo: { src: string };
    };
    expect(config.cta.length).toBeGreaterThan(0);
    expect(
      read(`tools/og-card/assets/${config.lockup}`).length,
    ).toBeGreaterThan(0);
    expect(read(`tools/og-card/${config.photo.src}`).length).toBeGreaterThan(0);
  });
});

describe("the two cards", () => {
  it("differ, since the editions publish different copy", () => {
    expect(manifestOf("commercial").image).not.toBe(
      manifestOf("open-source").image,
    );
  });
});
