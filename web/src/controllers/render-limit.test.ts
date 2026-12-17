import { describe, expect, it } from "vitest";
import { ApiError } from "@/lib/api";
import { limitNoticeCopy, limitOfRefusal } from "./render-limit";

const NOW = new Date("2026-12-17T10:00:00Z");
const limit = (details?: Record<string, unknown>, retryAfter?: number) =>
  limitOfRefusal(
    new ApiError("rate_limited", "x", 429, details, undefined, retryAfter),
    () => NOW.getTime(),
  );

describe("limitOfRefusal", () => {
  it("reads the reason, size and reset the API names", () => {
    expect(
      limit({
        reason: "render_day_limit",
        limit: 20,
        reset_at: "2026-12-18T06:00:00Z",
      }),
    ).toEqual({
      reason: "render_day_limit",
      max: 20,
      resetAt: new Date("2026-12-18T06:00:00Z"),
    });
  });

  it("falls back to Retry-After for the reset, and knows nothing else", () => {
    expect(limit(undefined, 90)).toEqual({
      reason: null,
      max: null,
      resetAt: new Date(NOW.getTime() + 90_000),
    });
  });

  it("ignores an unknown reason and a bad date", () => {
    expect(limit({ reason: "other", reset_at: "soon" })).toEqual({
      reason: null,
      max: null,
      resetAt: null,
    });
  });
});

describe("limitNoticeCopy", () => {
  it("names the 24-hour cap and when it lifts", () => {
    const text = limitNoticeCopy(
      {
        reason: "render_day_limit",
        max: 20,
        resetAt: new Date("2026-12-17T14:30:00Z"),
      },
      NOW,
    );
    expect(text).toMatch(
      /^You’ve used all 20 of today’s Try On pictures\. You can make more from .*\d/,
    );
  });

  it("says the hourly limit plainly with a time", () => {
    expect(
      limitNoticeCopy(
        {
          reason: "render_post_hour_limit",
          max: 3,
          resetAt: new Date("2026-12-17T10:40:00Z"),
        },
        NOW,
      ),
    ).toMatch(/^You’ve asked for a lot of pictures\. Try again from /);
  });

  it("keeps the short-retry line when nothing is known", () => {
    expect(limitNoticeCopy(undefined, NOW)).toBe("Try again in a few minutes.");
    expect(
      limitNoticeCopy({ reason: null, max: null, resetAt: null }, NOW),
    ).toBe("Try again in a few minutes.");
    expect(
      limitNoticeCopy(
        { reason: "render_day_limit", max: 20, resetAt: null },
        NOW,
      ),
    ).toBe("Try again in a few minutes.");
  });
});
