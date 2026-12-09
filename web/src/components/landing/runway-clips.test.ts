import { existsSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { RUNWAY_EVENTS } from "./runway-events";
import { scrubSrc, SCRUB_SMALL_PX } from "./runway-clips";

const RUNWAY_CLIPS = RUNWAY_EVENTS.map((event) => event.clip);
const EMERALD = RUNWAY_EVENTS.find((event) => event.id === "emerald")!.clip;

const PUBLIC = join(__dirname, "../../../public");

describe("runway clips", () => {
  it("names one clip per show, each walk once", () => {
    expect(RUNWAY_CLIPS.length).toBeGreaterThan(0);
    expect(new Set(RUNWAY_CLIPS.map((c) => c.id)).size).toBe(
      RUNWAY_CLIPS.length,
    );
  });

  it("picks the file by width class and container", () => {
    const clip = EMERALD;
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
    for (const clip of RUNWAY_CLIPS) {
      expect(clip.poster).toBe(`${clip.dir}/${clip.id}-first.avif`);
      expect(existsSync(join(PUBLIC, clip.poster))).toBe(true);
    }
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
