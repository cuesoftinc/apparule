// A draft holds body measurements: whose it is and how long it lasts.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import {
  clearMeasureDrafts,
  measureDraftScope,
  readMeasureDraft,
  writeMeasureDraft,
} from "./measure-draft";

const draft = { valuesCm: { waist: 81.3 }, heightCm: 172.7 };
const ada = measureDraftScope("acc-ada", "me");

describe("measure drafts", () => {
  beforeEach(() => {
    vi.useFakeTimers({ now: new Date("2026-12-29T10:00:00Z") });
    window.localStorage.clear();
    writeMeasureDraft(ada, draft);
  });
  afterEach(() => vi.useRealTimers());

  it("another account on the same device sees nothing", () => {
    expect(readMeasureDraft(measureDraftScope("acc-kiki", "me"))).toBeNull();
    expect(readMeasureDraft(ada)).toEqual(draft);
  });

  it("nothing is kept or read before the account is known", () => {
    const nobody = measureDraftScope(undefined, "me");
    writeMeasureDraft(nobody, draft);
    expect(readMeasureDraft(nobody)).toBeNull();
    expect(window.localStorage).toHaveLength(1);
  });

  it("gives way to a set typed later, on any device", () => {
    expect(readMeasureDraft(ada, "2026-12-29T09:59:00Z")).toEqual(draft);
    expect(readMeasureDraft(ada, "2026-12-29T10:01:00Z")).toBeNull();
    expect(window.localStorage).toHaveLength(0);
  });

  it("is dropped after a week", () => {
    vi.setSystemTime(new Date("2027-01-05T09:00:00Z"));
    expect(readMeasureDraft(ada)).toEqual(draft);
    vi.setSystemTime(new Date("2027-01-05T11:00:00Z"));
    expect(readMeasureDraft(ada)).toBeNull();
  });

  it("signing out removes every draft and nothing else", () => {
    window.localStorage.setItem("other", "kept");
    clearMeasureDrafts();
    expect(Object.keys(window.localStorage)).toEqual(["other"]);
  });
});
