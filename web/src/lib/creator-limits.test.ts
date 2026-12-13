import { describe, expect, it } from "vitest";
import { LIMITS, REEL_CAPTION_MAX, STORY_TEXT_MAX } from "./creator-limits";

describe("creator limits", () => {
  it("stories run 15 s with 80 characters of text", () => {
    expect(LIMITS.story.maxMs).toBe(15_000);
    expect(STORY_TEXT_MAX).toBe(80);
  });
  it("Reels run 3 to 90 s with 300 characters of caption", () => {
    expect(LIMITS.reel.minMs).toBe(3_000);
    expect(LIMITS.reel.maxMs).toBe(90_000);
    expect(REEL_CAPTION_MAX).toBe(300);
  });
});
