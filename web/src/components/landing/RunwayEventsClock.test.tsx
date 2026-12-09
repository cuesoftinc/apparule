// @vitest-environment jsdom
import { act, render } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { RunwayEvents } from "./RunwayEvents";

const scrub = vi.hoisted(() => ({
  props: null as null | { onFrame(): void; onFail(): void },
}));
vi.mock("./RunwayScrub", () => ({
  RunwayScrub: (props: {
    onFrame(): void;
    onFail(): void;
    clip?: { id: string };
  }) => {
    if ((props as { clip?: { id: string } }).clip?.id === "agbada-walk")
      scrub.props = props;
    return <video data-scene-video="" />;
  },
}));

describe("a runway show's first-frame clock", () => {
  beforeEach(() => {
    vi.useFakeTimers();
    scrub.props = null;
    vi.stubGlobal("matchMedia", () => ({
      matches: false,
      addEventListener() {},
      removeEventListener() {},
    }));
    vi.stubGlobal(
      "IntersectionObserver",
      class {
        constructor(cb: (e: { isIntersecting: boolean }[]) => void) {
          // every watcher sees the stage on screen at once
          setTimeout(() => cb([{ isIntersecting: true }]), 0);
        }
        observe() {}
        disconnect() {}
        unobserve() {}
      },
    );
  });
  afterEach(() => {
    vi.useRealTimers();
    vi.unstubAllGlobals();
  });

  const runway = (c: HTMLElement) =>
    c.querySelector<HTMLElement>("[data-stage='event-agbada']")!;

  it("falls back to the poster after 8 s with no frame, keeps the video mounted and shows it when a frame comes late", async () => {
    const { container } = render(<RunwayEvents />);
    await act(async () => {
      await vi.advanceTimersByTimeAsync(100);
    });
    expect(runway(container).dataset.phase).toBe("waiting");
    await act(async () => {
      await vi.advanceTimersByTimeAsync(10_000);
    });
    expect(runway(container).dataset.phase).toBe("fallback");
    expect(
      runway(container).closest("[data-event]")!.querySelector("video"),
    ).not.toBeNull();
    act(() => scrub.props!.onFrame());
    expect(runway(container).dataset.phase).toBe("drawn");
  });

  it("drops the video for good only when its file cannot be played", async () => {
    const { container } = render(<RunwayEvents />);
    await act(async () => {
      await vi.advanceTimersByTimeAsync(100);
    });
    act(() => scrub.props!.onFail());
    expect(runway(container).dataset.phase).toBe("fallback");
    expect(
      runway(container).closest("[data-event]")!.querySelector("video"),
    ).toBeNull();
  });
});
