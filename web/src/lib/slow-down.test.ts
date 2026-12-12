import { describe, expect, it } from "vitest";
import { ApiError } from "./api";
import { slowDownMessage } from "./slow-down";

const limited = new ApiError(
  "rate_limited",
  "Too many",
  429,
  undefined,
  undefined,
  30,
);

describe("slowDownMessage", () => {
  it("says to slow down for a 429 on each call", () => {
    expect(slowDownMessage(limited, "messages")).toBe(
      "You’re sending messages too fast. Wait a moment and try again.",
    );
    expect(slowDownMessage(limited, "reports")).toBe(
      "You’ve sent a lot of reports. Try again in a little while.",
    );
    expect(slowDownMessage(limited, "exports")).toBe(
      "You’ve exported a lot of sessions today. Try again tomorrow.",
    );
  });

  it("leaves every other failure to the generic message", () => {
    expect(
      slowDownMessage(new ApiError("internal", "x", 500), "messages"),
    ).toBeNull();
    expect(slowDownMessage(new Error("offline"), "reports")).toBeNull();
  });
});
