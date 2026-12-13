import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { CLIPS } from "./landing-clips";

// Every recording is remade from the current app by the one kept recorder; a recording with no recipe there goes
// stale (owner, 13 Dec 2026: orders still showed a tracking field the app had replaced).
const RECORDER = join(
  __dirname,
  "../../../../mobile/flutter/tool/landing_clips.sh",
);

function recordedClips(script: string): string[] {
  const loop = script.match(/^\s*for clip in ([^;\n]+);/m);
  return loop ? loop[1].trim().split(/\s+/) : [];
}

describe("landing clip recorder", () => {
  it("records every clip whose stage is recording", () => {
    const recorded = recordedClips(readFileSync(RECORDER, "utf8"));
    expect(recorded.length).toBeGreaterThan(0);
    const missing = Object.values(CLIPS)
      .filter(
        (clip) =>
          clip.stage === "recording" && clip.id && !recorded.includes(clip.id),
      )
      .map((clip) => clip.id);
    expect(missing).toEqual([]);
  });
});
