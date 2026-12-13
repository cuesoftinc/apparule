import { afterAll, describe, expect, it } from "vitest";
import { ApiError } from "@/lib/api";
import { setRenderTranslator } from "@/i18n/marker";
import { render as fillMessage } from "@/i18n/messages";
import { rateLimitedMessage } from "./rate-limit-copy";

const refused = (retryAfter?: number) =>
  new ApiError(
    "rate_limited",
    "Too many code requests. Please try again later",
    429,
    undefined,
    undefined,
    retryAfter,
  );

setRenderTranslator((text, args) => fillMessage(text, "en", args));
afterAll(() => setRenderTranslator(null));

describe("rateLimitedMessage", () => {
  it("names the minutes the API asked a person to wait for a code", () => {
    expect(rateLimitedMessage(refused(3600), "request")).toBe(
      "Too many codes requested. Try again in 60 minutes.",
    );
    expect(rateLimitedMessage(refused(61), "request")).toBe(
      "Too many codes requested. Try again in 2 minutes.",
    );
  });

  it("names the seconds when the wait is under a minute", () => {
    expect(rateLimitedMessage(refused(30), "request")).toBe(
      "Wait 30 seconds before asking for another code.",
    );
  });

  it("names the minutes for a refused code attempt", () => {
    expect(rateLimitedMessage(refused(900), "verify")).toBe(
      "Too many sign-in attempts. Try again in 15 minutes.",
    );
  });

  it("falls back to a plain line when the API gave no wait", () => {
    expect(rateLimitedMessage(refused(), "request")).toBe(
      "Too many tries. Wait a little and try again.",
    );
  });
});
