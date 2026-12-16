import { describe, expect, it } from "vitest";
import { pictureOf, stateForOutcome, type Picture } from "./try-on-photo-state";

const prev: Picture = { imageUrl: "/old.jpg", personKind: "body" };

describe("stateForOutcome", () => {
  it("ready carries the picture and who it shows", () => {
    expect(
      stateForOutcome(
        { kind: "ready", imageUrl: "/new.jpg", personKind: "photo" },
        prev,
        false,
      ),
    ).toEqual({
      kind: "ready",
      picture: { imageUrl: "/new.jpg", personKind: "photo" },
    });
  });

  it("a cancelled request changes nothing", () => {
    expect(stateForOutcome({ kind: "cancelled" }, prev, false)).toBeNull();
  });

  it("asks consent once: a second ask after Not Now falls to the 3D view", () => {
    expect(stateForOutcome({ kind: "consent_required" }, null, false)).toEqual({
      kind: "consent",
    });
    expect(stateForOutcome({ kind: "consent_required" }, null, true)).toEqual({
      kind: "off",
    });
  });

  it("asks which body to show before a portrait for a body never chosen", () => {
    expect(
      stateForOutcome({ kind: "body_choice_required" }, prev, false),
    ).toEqual({ kind: "body_choice" });
  });

  it("hands off to the vault, falls back to 3D when the part is off", () => {
    expect(
      stateForOutcome({ kind: "no_person", next: "choose_look" }, null, false),
    ).toEqual({ kind: "no_person", next: "choose_look" });
    expect(stateForOutcome({ kind: "capability_off" }, null, false)).toEqual({
      kind: "off",
    });
  });

  it("keeps the previous picture through a rate limit, fails the rest with a way on", () => {
    expect(stateForOutcome({ kind: "rate_limited" }, prev, false)).toEqual({
      kind: "rate_limited",
      previous: prev,
    });
    expect(stateForOutcome({ kind: "timeout" }, prev, false)).toEqual({
      kind: "failed",
      reason: "timeout",
      offline: false,
    });
    expect(
      stateForOutcome({ kind: "error", offline: true }, prev, false),
    ).toEqual({ kind: "failed", reason: "error", offline: true });
    expect(stateForOutcome({ kind: "not_found" }, prev, false)).toMatchObject({
      kind: "failed",
    });
  });

  it("an empty provider balance is its own calm state, not a failure", () => {
    expect(stateForOutcome({ kind: "unavailable" }, prev, false)).toEqual({
      kind: "unavailable",
    });
  });
});

describe("pictureOf", () => {
  it("finds the picture under a ready, rendering or rate limited state only", () => {
    expect(pictureOf({ kind: "ready", picture: prev })).toBe(prev);
    expect(pictureOf({ kind: "rendering", previous: prev })).toBe(prev);
    expect(pictureOf({ kind: "rate_limited", previous: prev })).toBe(prev);
    expect(pictureOf({ kind: "consent" })).toBeNull();
    expect(pictureOf({ kind: "idle" })).toBeNull();
  });
});
