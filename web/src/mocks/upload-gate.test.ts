// TEST_MODE upload gate: the file name picks the outcome.
import { describe, expect, it } from "vitest";
import { MockApiError } from "./http";
import { enforceGate, fileAppeal } from "./upload-gate";

function refusal(name: string): MockApiError {
  try {
    enforceGate(name);
  } catch (e) {
    if (e instanceof MockApiError) return e;
    throw e;
  }
  throw new Error(`${name} was not refused`);
}

describe("mock upload gate", () => {
  it("allows ordinary names", () => {
    expect(() => enforceGate("ankara-gown.jpg")).not.toThrow();
  });

  it("a starting safety check answers 503 once, then lets the photo through", () => {
    const first = refusal("safety-starting-look.jpg");
    expect(first.status).toBe(503);
    expect(first.details).toMatchObject({ reason: "moderation_unavailable" });
    expect(() => enforceGate("safety-starting-look.jpg")).not.toThrow();
  });

  it("refuses by marker with a plain message and a 422", () => {
    for (const [name, code] of [
      ["not-fashion-cat.jpg", "refused_not_fashion"],
      ["unsure-blur.jpg", "refused_unsure"],
      ["unsafe-one.jpg", "refused_unsafe"],
    ]) {
      const e = refusal(name);
      expect(e.code).toBe(code);
      expect(e.status).toBe(422);
      expect(e.message.length).toBeGreaterThan(20);
      expect(e.details?.outcome).toBe(code);
    }
  });

  it("returns an appeal token only for an unsure photo", () => {
    expect(refusal("not-fashion.jpg").details?.appeal_token).toBeUndefined();
    expect(refusal("unsafe.jpg").details?.appeal_token).toBeUndefined();
    expect(refusal("unsure.jpg").details?.appeal_token).toMatch(
      /^mock-appeal-/,
    );
  });

  it("sends a token for review, and rejects an unknown one", () => {
    const token = refusal("unsure.jpg").details?.appeal_token as string;
    expect(fileAppeal(token).status).toBe("in_review");
    expect(() => fileAppeal("nope")).toThrow(/couldn't find/);
  });
});
