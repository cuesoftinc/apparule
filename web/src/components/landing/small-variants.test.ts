import { describe, expect, it } from "vitest";
import { posterSrcSet } from "./landing-clips";
import { objectSrcSet } from "./small-variants";

const HASHED = /\.\w+\?v=[0-9a-f]{10} \d+w/;

describe("landing srcsets", () => {
  it("offer a cut-out narrower than its file, every URL hashed", () => {
    const set = objectSrcSet("hero-tape").split(", ");
    expect(set.map((c) => c.split(" ")[1])).toEqual(["256w", "512w", "736w"]);
    for (const candidate of set) expect(candidate).toMatch(HASHED);
  });

  it("skip a copy as wide as the file itself", () => {
    expect(objectSrcSet("designers-dressform")).toMatch(/^.*w256.* 256w, /);
    expect(objectSrcSet("designers-dressform").split(", ")).toHaveLength(2);
  });

  it("offer a narrow poster, hashed", () => {
    const set = posterSrcSet("orders", "dark", "first").split(", ");
    expect(set.map((c) => c.split(" ")[1])).toEqual(["352w", "704w"]);
    for (const candidate of set) expect(candidate).toMatch(HASHED);
  });
});
