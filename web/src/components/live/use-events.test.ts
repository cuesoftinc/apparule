import { describe, expect, it } from "vitest";
import { withRsvp } from "@/controllers/use-events";
import { event } from "./fixtures";

describe("withRsvp", () => {
  it("adds one going and clears on a second tap", () => {
    const first = withRsvp(event(), "going");
    expect(first.my_rsvp?.state).toBe("going");
    expect(first.going_count).toBe(129);
    const cleared = withRsvp(first, "going");
    expect(cleared.my_rsvp).toBeUndefined();
    expect(cleared.going_count).toBe(128);
  });

  it("moves one person from going to interested", () => {
    const going = withRsvp(event(), "going");
    const moved = withRsvp(going, "interested");
    expect(moved.going_count).toBe(128);
    expect(moved.interested_count).toBe(343);
    expect(moved.my_rsvp?.state).toBe("interested");
  });
});
