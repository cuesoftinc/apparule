import { describe, expect, it, vi } from "vitest";
import {
  hasUnsavedWork,
  registerUnsavedWork,
  saveUnsavedWork,
} from "./unsaved-work";

describe("unsaved work", () => {
  it("is held while a screen has registered it", () => {
    expect(hasUnsavedWork()).toBe(false);
    const done = registerUnsavedWork("composer");
    expect(hasUnsavedWork()).toBe(true);
    done();
    expect(hasUnsavedWork()).toBe(false);
  });

  it("asks each screen to keep what it can", () => {
    const a = vi.fn();
    const b = vi.fn();
    const doneA = registerUnsavedWork("a", a);
    const doneB = registerUnsavedWork("b", b);
    const doneC = registerUnsavedWork("c");
    saveUnsavedWork();
    expect(a).toHaveBeenCalledTimes(1);
    expect(b).toHaveBeenCalledTimes(1);
    doneA();
    doneB();
    doneC();
  });

  it("lets a stale unregister leave a newer registration alone", () => {
    const first = registerUnsavedWork("composer");
    const second = registerUnsavedWork("composer");
    first();
    expect(hasUnsavedWork()).toBe(true);
    second();
    expect(hasUnsavedWork()).toBe(false);
  });
});
