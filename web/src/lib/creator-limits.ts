// Limits of the creators (D67 stories, D68 Reels, upload gate §6).
export type CreatorKind = "story" | "reel";

export const LIMITS = {
  story: { maxMs: 15_000, maxSeconds: 15, minMs: 0, textMax: 80 },
  reel: { maxMs: 90_000, maxSeconds: 90, minMs: 3_000, textMax: 300 },
} as const;

/** The most a story overlay, or a Reel caption, holds. */
export const STORY_TEXT_MAX = LIMITS.story.textMax;
export const REEL_CAPTION_MAX = LIMITS.reel.textMax;

/** The kept part of a clip, in milliseconds from its start. */
export interface Trim {
  startMs: number;
  endMs: number;
}
