import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { BODY_HDRI_URL } from "./bodyLighting";

// Measure and Try On show the same person, so they must be lit the same: one
// viewer, one HDRI, one scene config.
const SRC = join(__dirname, "..", "..");

function sources(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return sources(path);
    return /\.(ts|tsx)$/.test(name) && !/\.(test|dev)\./.test(name)
      ? [path]
      : [];
  });
}

describe("the shared 3D body lighting", () => {
  const files = sources(SRC).filter((f) => !f.includes("/landing/"));
  const text = (f: string) => readFileSync(f, "utf8");

  it("lights the body with the studio HDRI", () => {
    expect(BODY_HDRI_URL).toContain("studio.hdr");
  });

  it("mounts every BodyViewer with the one HDRI constant", () => {
    const mounts = files.filter((f) => /<BodyViewer\b/.test(text(f)));
    expect(mounts.length).toBeGreaterThanOrEqual(2);
    for (const f of mounts) {
      expect(text(f), f).toContain("hdriUrl={BODY_HDRI_URL}");
    }
  });

  it("names the studio HDRI, exposure and tone mapping in one place each", () => {
    const own = files.filter((f) =>
      /studio\.hdr|toneMappingExposure|ACESFilmicToneMapping/.test(text(f)),
    );
    expect(own.map((f) => f.slice(SRC.length + 1)).sort()).toEqual([
      "components/body-viewer/bodyLighting.ts",
      "components/body-viewer/bodyScene.ts",
    ]);
  });
});
