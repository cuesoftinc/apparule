import { existsSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  RUNWAY_CLIPS,
  RUNWAY_SCENE_CLIP,
  scrubSrc,
  SCRUB_SMALL_PX,
} from "./runway-clips";

const PUBLIC = join(__dirname, "../../../public");

describe("runway clips", () => {
  it("names the clip the scene scrubs, one entry per walk", () => {
    expect(RUNWAY_CLIPS.length).toBeGreaterThan(0);
    expect(RUNWAY_CLIPS).toContain(RUNWAY_SCENE_CLIP);
    expect(new Set(RUNWAY_CLIPS.map((c) => c.id)).size).toBe(
      RUNWAY_CLIPS.length,
    );
  });

  it("picks the file by width class and container", () => {
    const clip = RUNWAY_SCENE_CLIP;
    expect(scrubSrc(clip, false, true)).toBe(
      "/landing/runway/runway-scrub-720.webm",
    );
    expect(scrubSrc(clip, false, false)).toBe(
      "/landing/runway/runway-scrub-720.mp4",
    );
    expect(scrubSrc(clip, true, true)).toBe(
      "/landing/runway/runway-scrub-480.webm",
    );
    expect(scrubSrc(clip, true, false)).toBe(
      "/landing/runway/runway-scrub-480.mp4",
    );
    expect(SCRUB_SMALL_PX).toBe(480);
  });

  it("has every file on disk, each at most 8 MB, and the poster", () => {
    let read = 0;
    for (const clip of RUNWAY_CLIPS)
      for (const small of [false, true])
        for (const webm of [false, true]) {
          const file = join(PUBLIC, scrubSrc(clip, small, webm));
          expect(existsSync(file), file).toBe(true);
          expect(statSync(file).size).toBeLessThanOrEqual(8 * 1024 * 1024);
          read += 1;
        }
    expect(read).toBe(RUNWAY_CLIPS.length * 4);
    expect(RUNWAY_SCENE_CLIP.poster).toBe(
      `${RUNWAY_SCENE_CLIP.dir}/${RUNWAY_SCENE_CLIP.id}-first.avif`,
    );
    expect(existsSync(join(PUBLIC, RUNWAY_SCENE_CLIP.poster))).toBe(true);
  });

  it("lists the scrub files and poster in the licence table as the owner's paid clip", async () => {
    const { readFileSync } = await import("node:fs");
    const licence = readFileSync(
      join(PUBLIC, "landing/runway/ASSET-LICENSES.md"),
      "utf8",
    );
    for (const name of [
      "runway-scrub-720.mp4",
      "runway-scrub-720.webm",
      "runway-scrub-480.mp4",
      "runway-scrub-480.webm",
    ])
      expect(licence).toContain(name);
    expect(licence).toContain("runway-scrub-first.avif");
    expect(licence).toContain("Seedance 2.5");
    expect(licence).toContain("2026-12-09, owner-paid");
  });
});
