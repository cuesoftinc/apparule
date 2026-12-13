// Impressions count after half the card is visible for a second, once.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { render } from "@testing-library/react";

const event = vi.fn().mockResolvedValue(undefined);
vi.mock("@/models/repositories/ads-repo", () => ({
  adsRepo: { event: (...a: unknown[]) => event(...a) },
}));

import { reportAdClick, useAdImpression } from "./use-ad-tracking";

let callback: IntersectionObserverCallback;
class FakeObserver {
  constructor(cb: IntersectionObserverCallback) {
    callback = cb;
  }
  observe() {}
  disconnect() {}
}

function Card({ serveId }: { serveId: string }) {
  const ref = useAdImpression(serveId);
  return <div ref={ref}>ad</div>;
}

const see = (ratio: number) =>
  callback(
    [{ intersectionRatio: ratio } as IntersectionObserverEntry],
    {} as IntersectionObserver,
  );

beforeEach(() => {
  vi.useFakeTimers();
  vi.stubGlobal("IntersectionObserver", FakeObserver);
  event.mockClear();
});
afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

describe("ad tracking", () => {
  it("reports one impression after a second at half visible", () => {
    render(<Card serveId="s-1" />);
    see(0.6);
    vi.advanceTimersByTime(999);
    expect(event).not.toHaveBeenCalled();
    vi.advanceTimersByTime(2);
    expect(event).toHaveBeenCalledWith("s-1", false);
  });

  it("counts nothing when the card scrolls away first", () => {
    render(<Card serveId="s-2" />);
    see(0.9);
    vi.advanceTimersByTime(500);
    see(0.1);
    vi.advanceTimersByTime(2000);
    expect(event).not.toHaveBeenCalled();
  });

  it("reports a click", () => {
    reportAdClick("s-3");
    reportAdClick(undefined);
    expect(event).toHaveBeenCalledTimes(1);
    expect(event).toHaveBeenCalledWith("s-3", true);
  });
});
