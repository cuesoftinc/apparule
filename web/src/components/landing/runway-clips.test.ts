import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { RUNWAY_EVENTS } from "./runway-events";
import { scrubSrc, SCRUB_SMALL_PX } from "./runway-clips";

const RUNWAY_CLIPS = RUNWAY_EVENTS.map((event) => event.clip);
const FIRST = RUNWAY_EVENTS[0].clip;

const PUBLIC = join(__dirname, "../../../public");

describe("runway clips", () => {
  it("names one clip per show, each walk once", () => {
    expect(RUNWAY_CLIPS.length).toBeGreaterThan(0);
    expect(new Set(RUNWAY_CLIPS.map((c) => c.id)).size).toBe(
      RUNWAY_CLIPS.length,
    );
  });

  it("picks the file by width class and container", () => {
    const clip = FIRST;
    expect(scrubSrc(clip, false, true)).toBe(
      `${FIRST.dir}/${FIRST.id}-720.webm`,
    );
    expect(scrubSrc(clip, false, false)).toBe(
      `${FIRST.dir}/${FIRST.id}-720.mp4`,
    );
    expect(scrubSrc(clip, true, true)).toBe(
      `${FIRST.dir}/${FIRST.id}-480.webm`,
    );
    expect(scrubSrc(clip, true, false)).toBe(
      `${FIRST.dir}/${FIRST.id}-480.mp4`,
    );
    expect(SCRUB_SMALL_PX).toBe(480);
  });

  it("names the poster after the clip, under the clip's folder", () => {
    for (const clip of RUNWAY_CLIPS)
      expect(clip.poster).toBe(`${clip.dir}/${clip.id}-first.avif`);
  });

  it("lists the scrub files and poster of every show in the licence table as the owner's paid clip", async () => {
    const { readFileSync } = await import("node:fs");
    const licence = readFileSync(
      join(PUBLIC, "landing/events/ASSET-LICENSES.md"),
      "utf8",
    );
    for (const clip of RUNWAY_CLIPS) {
      for (const size of [720, 480])
        for (const ext of ["mp4", "webm"])
          expect(licence).toContain(`${clip.id}-${size}.${ext}`);
      expect(licence).toContain(`${clip.id}-first.avif`);
    }
    expect(licence).toContain("Seedance 2.5");
    expect(licence).toContain("2026-12-09, owner-paid");
  });
});
