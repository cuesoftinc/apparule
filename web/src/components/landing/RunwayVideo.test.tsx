import { act, fireEvent, render, screen } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { formatClock, RunwayVideo } from "./RunwayVideo";
import { landingAsset } from "@/lib/public-asset";

// The film waits for the page to settle (settled.ts); a test settles it by hand.
let settle: () => void;
vi.mock("./settled", () => ({
  whenSettled: (run: () => void) => {
    settle = run;
    return () => {};
  },
}));

// jsdom has no media pipeline: a small fake plays, pauses and seeks.
const clock = new WeakMap<HTMLMediaElement, number>();
const state = new WeakMap<
  HTMLMediaElement,
  { paused: boolean; ready: number }
>();
const media = (el: HTMLMediaElement) => {
  let s = state.get(el);
  if (!s) {
    s = { paused: true, ready: 0 };
    state.set(el, s);
  }
  return s;
};

let observe: (entry: Partial<IntersectionObserverEntry>) => void;
let reducedMotion: boolean;
const playSpy = vi.fn();
const pauseSpy = vi.fn();

beforeEach(() => {
  reducedMotion = false;
  playSpy.mockClear();
  pauseSpy.mockClear();
  vi.stubGlobal(
    "IntersectionObserver",
    class {
      constructor(cb: IntersectionObserverCallback) {
        observe = (entry) =>
          cb([entry as IntersectionObserverEntry], this as never);
      }
      observe() {}
      disconnect() {}
      unobserve() {}
    },
  );
  window.matchMedia = ((query: string) => ({
    matches: query.includes("reduce") && reducedMotion,
    media: query,
    addEventListener: () => {},
    removeEventListener: () => {},
  })) as unknown as typeof window.matchMedia;
  const proto = HTMLMediaElement.prototype;
  vi.spyOn(proto, "load").mockImplementation(function (this: HTMLMediaElement) {
    media(this).ready = 4;
    fireEvent.loadedMetadata(this);
  });
  vi.spyOn(proto, "play").mockImplementation(function (this: HTMLMediaElement) {
    playSpy();
    media(this).paused = false;
    fireEvent.play(this);
    fireEvent.playing(this);
    return Promise.resolve();
  });
  vi.spyOn(proto, "pause").mockImplementation(function (
    this: HTMLMediaElement,
  ) {
    pauseSpy();
    media(this).paused = true;
    fireEvent.pause(this);
  });
  vi.spyOn(proto, "canPlayType").mockReturnValue("");
  Object.defineProperty(proto, "paused", {
    configurable: true,
    get(this: HTMLMediaElement) {
      return media(this).paused;
    },
  });
  Object.defineProperty(proto, "readyState", {
    configurable: true,
    get(this: HTMLMediaElement) {
      return media(this).ready;
    },
  });
  Object.defineProperty(proto, "duration", {
    configurable: true,
    get: () => 10,
  });
  Object.defineProperty(proto, "currentTime", {
    configurable: true,
    get(this: HTMLMediaElement) {
      return clock.get(this) ?? 0;
    },
    set(this: HTMLMediaElement, value: number) {
      clock.set(this, value);
      fireEvent.seeked(this);
    },
  });
});

afterEach(() => {
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
});

function setup({ settled = true }: { settled?: boolean } = {}) {
  render(
    <div style={{ width: 361 }}>
      <RunwayVideo
        poster="/landing/runway/runway-first.avif"
        alt="A model walking down a runway"
      />
    </div>,
  );
  const video = screen.getByTestId("runway-video") as HTMLVideoElement;
  if (settled) act(() => settle());
  return {
    video,
    play: screen.getByTestId("runway-play"),
    scrub: screen.getByTestId("runway-scrub"),
    time: screen.getByTestId("runway-time"),
  };
}

const inView = (isIntersecting: boolean) =>
  act(() => observe({ isIntersecting }));

describe("formatClock", () => {
  it("writes minutes and zero-padded seconds, never negative", () => {
    expect(formatClock(0)).toBe("0:00");
    expect(formatClock(3.9)).toBe("0:03");
    expect(formatClock(10)).toBe("0:10");
    expect(formatClock(67)).toBe("1:07");
    expect(formatClock(-4)).toBe("0:00");
    expect(formatClock(Number.NaN)).toBe("0:00");
  });
});

describe("RunwayVideo", () => {
  it("shows the clip's own first frame, the clock and Play, and loads nothing until seen", () => {
    const { video, play, time } = setup();
    expect(video).toHaveAttribute(
      "poster",
      "/landing/runway/runway-first.avif",
    );
    expect(video).toHaveAccessibleName("A model walking down a runway");
    expect(video).toHaveAttribute("preload", "none");
    expect(video.getAttribute("src")).toBeNull();
    expect(video.muted).toBe(true);
    expect(video).toHaveAttribute("playsinline");
    expect(video).toHaveAttribute("loop");
    // the poster is the clip's first frame: the video is never hidden or faded
    expect(video.className).not.toMatch(/opacity|transition|duration-/);
    expect(play).toHaveAccessibleName("Play Runway Walk");
    expect(time).toHaveTextContent("0:00 / 0:10");
    expect(playSpy).not.toHaveBeenCalled();
  });

  it("starts muted when half the film is in view and pauses when it leaves", () => {
    const { video, play } = setup();
    inView(true);
    expect(video.getAttribute("src")).toBe(
      landingAsset("/landing/runway/runway-480p.mp4"),
    );
    expect(video.muted).toBe(true);
    expect(playSpy).toHaveBeenCalledTimes(1);
    expect(play).toHaveAccessibleName("Pause Runway Walk");
    inView(false);
    expect(pauseSpy).toHaveBeenCalled();
    expect(play).toHaveAccessibleName("Play Runway Walk");
  });

  it("fetches nothing and plays nothing before the page has settled, then starts the film in view", () => {
    const { video } = setup({ settled: false });
    inView(true);
    expect(video.getAttribute("src")).toBeNull();
    expect(playSpy).not.toHaveBeenCalled();
    act(() => settle());
    expect(video.getAttribute("src")).not.toBeNull();
    expect(playSpy).toHaveBeenCalledTimes(1);
  });

  it("does not autoplay under Reduce Motion but plays on Play", () => {
    reducedMotion = true;
    const { video, play } = setup();
    inView(true);
    expect(playSpy).not.toHaveBeenCalled();
    expect(video.getAttribute("src")).toBeNull();
    fireEvent.click(play);
    expect(playSpy).toHaveBeenCalledTimes(1);
    expect(play).toHaveAccessibleName("Pause Runway Walk");
  });

  it("holds a pause the viewer chose, even when the film re-enters the view", () => {
    const { play } = setup();
    inView(true);
    fireEvent.click(play);
    expect(play).toHaveAccessibleName("Play Runway Walk");
    playSpy.mockClear();
    inView(false);
    inView(true);
    expect(playSpy).not.toHaveBeenCalled();
    fireEvent.click(play);
    expect(playSpy).toHaveBeenCalledTimes(1);
  });

  it("loops while in view, with no Replay state", () => {
    const { video, play } = setup();
    inView(true);
    expect(video).toHaveAttribute("loop");
    expect(playSpy).toHaveBeenCalledTimes(1);
    expect(play).toHaveAccessibleName("Pause Runway Walk");
    expect(screen.queryByLabelText(/Replay/)).toBeNull();
  });

  it("shows the real elapsed time against the real length", () => {
    const { video, time, scrub } = setup();
    inView(true);
    clock.set(video, 3.4);
    fireEvent.timeUpdate(video);
    expect(time).toHaveTextContent("0:03 / 0:10");
    expect(scrub).toHaveAttribute("aria-valuenow", "3");
    expect(scrub).toHaveAttribute("aria-valuetext", "0:03 of 0:10");
    expect(screen.getByTestId("runway-fill")).toHaveStyle({ width: "34%" });
  });

  it("scrubs by pointer to the spot pressed", () => {
    const { video, scrub, time } = setup();
    inView(true);
    vi.spyOn(
      scrub.firstElementChild as HTMLElement,
      "getBoundingClientRect",
    ).mockReturnValue({
      left: 100,
      width: 56,
      top: 0,
      height: 4,
      right: 156,
      bottom: 4,
      x: 100,
      y: 0,
      toJSON: () => ({}),
    });
    fireEvent.pointerDown(scrub, { clientX: 128, pointerId: 1 });
    expect(video.currentTime).toBeCloseTo(5, 5);
    fireEvent.pointerMove(scrub, { clientX: 142, pointerId: 1 });
    expect(video.currentTime).toBeCloseTo(7.5, 5);
    fireEvent.pointerUp(scrub, { pointerId: 1 });
    expect(time).toHaveTextContent("0:07 / 0:10");
  });

  it("scrubs by keyboard, one second, five seconds, start and end", () => {
    const { video, scrub } = setup();
    inView(true);
    scrub.focus();
    expect(scrub).toHaveFocus();
    fireEvent.keyDown(scrub, { key: "ArrowRight" });
    expect(video.currentTime).toBe(1);
    fireEvent.keyDown(scrub, { key: "PageUp" });
    expect(video.currentTime).toBe(6);
    fireEvent.keyDown(scrub, { key: "ArrowLeft" });
    expect(video.currentTime).toBe(5);
    fireEvent.keyDown(scrub, { key: "End" });
    expect(video.currentTime).toBe(10);
    fireEvent.keyDown(scrub, { key: "Home" });
    expect(video.currentTime).toBe(0);
  });

  it("scrubbing before anything loaded loads the clip and lands on the spot", () => {
    const { video, scrub } = setup();
    vi.spyOn(
      scrub.firstElementChild as HTMLElement,
      "getBoundingClientRect",
    ).mockReturnValue({
      left: 0,
      width: 100,
      top: 0,
      height: 4,
      right: 100,
      bottom: 4,
      x: 0,
      y: 0,
      toJSON: () => ({}),
    });
    fireEvent.pointerDown(scrub, { clientX: 80, pointerId: 1 });
    expect(video.getAttribute("src")).not.toBeNull();
    expect(video.currentTime).toBeCloseTo(8, 5);
  });

  it("is keyboard reachable and says it is clickable", () => {
    const { play, scrub } = setup();
    expect(play.tagName).toBe("BUTTON");
    expect(play.className).toContain("cursor-pointer");
    expect(play.className).toContain("hover:");
    expect(play.className).toContain("active:");
    expect(play.className).toContain("focus-visible:outline-2");
    expect(scrub).toHaveAttribute("role", "slider");
    expect(scrub.className).toContain("cursor-pointer");
    expect(scrub.className).toContain("focus-visible:outline-2");
  });
});
