import { existsSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { CLIPS } from "./landing-clips";

// A phone whose recording exists plays it; a still never replaces a video (owner, 13 Dec 2026: the reels stopped
// playing). The only stills over a recording are the screens whose recording shows a body from an old model, until
// they are recorded again from the one model.
const OLD_BODY_RECORDING = new Set(["capture", "measurements"]);
const CLIP_DIR = join(__dirname, "../../../public/landing/clips");

describe("landing phone clips", () => {
  it("every clip with a recording plays it", () => {
    const stills = Object.values(CLIPS)
      .filter(
        (clip) =>
          clip.id &&
          existsSync(join(CLIP_DIR, `${clip.id}-light-704.mp4`)) &&
          !OLD_BODY_RECORDING.has(clip.id) &&
          clip.stage !== "recording",
      )
      .map((clip) => clip.id);
    expect(stills).toEqual([]);
  });
});
