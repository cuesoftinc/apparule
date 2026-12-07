import { describe, expect, it, vi } from "vitest";
import { announcePosted, onPosted } from "./creator-events";

describe("creator events", () => {
  it("tells listeners what was posted until they leave", () => {
    const listener = vi.fn();
    const off = onPosted(listener);
    announcePosted("story");
    off();
    announcePosted("reel");
    expect(listener).toHaveBeenCalledTimes(1);
    expect(listener).toHaveBeenCalledWith("story");
  });
});
