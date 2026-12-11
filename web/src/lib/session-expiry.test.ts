import { describe, expect, it } from "vitest";
import { rememberExpiredReturn, takeSignInLocation } from "./session-expiry";

describe("sign-in after an ended session", () => {
  it("is plain /signin when no session ended", () => {
    expect(takeSignInLocation()).toBe("/signin");
  });

  it("carries the page the session ended on, once", () => {
    rememberExpiredReturn("/dashboard/orders/o1?tab=thread");
    expect(takeSignInLocation()).toBe(
      "/signin?next=%2Fdashboard%2Forders%2Fo1%3Ftab%3Dthread",
    );
    expect(takeSignInLocation()).toBe("/signin");
  });
});
