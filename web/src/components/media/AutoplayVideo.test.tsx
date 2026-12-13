// A feed video plays muted when half shows, one at a time, and the sound choice carries over.
import { act, fireEvent, render, screen } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("hls.js", () => ({
  default: class {
    static isSupported = () => true;
    static Events = { ERROR: "e" };
    static ErrorTypes = { MEDIA_ERROR: "m" };
    loadSource = vi.fn();
    attachMedia = vi.fn();
    destroy = vi.fn();
    on = vi.fn();
  },
}));
vi.mock("next/image", () => ({
  default: ({ alt, src }: { alt: string; src: string }) => (
    // eslint-disable-next-line @next/next/no-img-element
    <img alt={alt} src={src} />
  ),
}));

import { AutoplayVideo } from "./AutoplayVideo";
import { resetFeedVideoState } from "./feed-video-state";

type Callback = (entries: Partial<IntersectionObserverEntry>[]) => void;
const observers: { cb: Callback; margin: string; el: Element }[] = [];

class FakeObserver {
  margin: string;
  cb: Callback;
  constructor(cb: Callback, opts?: IntersectionObserverInit) {
    this.cb = cb;
    this.margin = opts?.rootMargin ?? "";
  }
  observe(el: Element) {
    observers.push({ cb: this.cb, margin: this.margin, el });
  }
  disconnect() {}
  unobserve() {}
}

function show(el: Element, ratio: number) {
  act(() => {
    for (const o of observers.filter((x) => x.el === el)) {
      o.cb([
        {
          isIntersecting: o.margin ? ratio > -1 : ratio > 0,
          intersectionRatio: ratio,
        },
      ]);
    }
  });
}

const plays = new Map<HTMLMediaElement, number>();

beforeEach(() => {
  observers.length = 0;
  plays.clear();
  resetFeedVideoState();
  vi.stubGlobal("IntersectionObserver", FakeObserver);
  vi.stubGlobal(
    "matchMedia",
    (q: string) =>
      ({
        matches: false,
        media: q,
        addEventListener: () => {},
        removeEventListener: () => {},
      }) as unknown as MediaQueryList,
  );
  vi.spyOn(HTMLMediaElement.prototype, "canPlayType").mockReturnValue("maybe");
  vi.spyOn(HTMLMediaElement.prototype, "load").mockImplementation(() => {});
  vi.spyOn(HTMLMediaElement.prototype, "pause").mockImplementation(function (
    this: HTMLMediaElement,
  ) {
    plays.set(this, 0);
  });
  vi.spyOn(HTMLMediaElement.prototype, "play").mockImplementation(function (
    this: HTMLMediaElement,
  ) {
    plays.set(this, 1);
    return Promise.resolve();
  });
});

afterEach(() => vi.unstubAllGlobals());

function two() {
  return render(
    <>
      <div data-testid="a">
        <AutoplayVideo manifest="/a.m3u8" poster="/a.jpg" label="A" />
      </div>
      <div data-testid="b">
        <AutoplayVideo manifest="/b.m3u8" poster="/b.jpg" label="B" />
      </div>
    </>,
  );
}

describe("AutoplayVideo", () => {
  it("shows the poster, mounts no player until near, and plays muted at half", () => {
    two();
    const a = screen.getByTestId("a").firstElementChild!;
    expect(screen.getByAltText("A")).toBeTruthy();
    expect(a.querySelector("video")).toBeNull();
    show(a, 0.3);
    const video = a.querySelector("video")!;
    expect(video).toBeTruthy();
    expect(plays.get(video) ?? 0).toBe(0);
    show(a, 0.6);
    expect(plays.get(video)).toBe(1);
    expect(video.muted).toBe(true);
    expect(video.loop).toBe(true);
  });

  it("plays only the most visible video and pauses it when it scrolls away", () => {
    two();
    const a = screen.getByTestId("a").firstElementChild!;
    const b = screen.getByTestId("b").firstElementChild!;
    show(a, 0.6);
    show(b, 0.55);
    const va = a.querySelector("video")!;
    const vb = b.querySelector("video")!;
    expect(plays.get(va)).toBe(1);
    expect(plays.get(vb) ?? 0).toBe(0);
    show(a, 0.2);
    expect(plays.get(va)).toBe(0);
    expect(plays.get(vb)).toBe(1);
    show(a, 0.9);
    expect(plays.get(va)).toBe(1);
    expect(plays.get(vb)).toBe(0);
  });

  it("one tap unmutes and every feed video follows", () => {
    two();
    const a = screen.getByTestId("a").firstElementChild!;
    const b = screen.getByTestId("b").firstElementChild!;
    show(a, 0.6);
    show(b, 0.3);
    fireEvent.click(screen.getAllByLabelText("Sound off")[0]!);
    expect(a.querySelector("video")!.muted).toBe(false);
    expect(b.querySelector("video")!.muted).toBe(false);
    expect(screen.getAllByLabelText("Sound on")).toHaveLength(2);
  });

  it("pauses when the tab is hidden", () => {
    two();
    const a = screen.getByTestId("a").firstElementChild!;
    show(a, 0.6);
    const va = a.querySelector("video")!;
    expect(plays.get(va)).toBe(1);
    vi.spyOn(document, "visibilityState", "get").mockReturnValue("hidden");
    act(() => {
      document.dispatchEvent(new Event("visibilitychange"));
    });
    expect(plays.get(va)).toBe(0);
  });

  it("holds the poster with a play button under the browser's data saver", () => {
    vi.stubGlobal(
      "matchMedia",
      (q: string) =>
        ({
          matches: q.includes("reduced-data"),
          media: q,
          addEventListener: () => {},
          removeEventListener: () => {},
        }) as unknown as MediaQueryList,
    );
    two();
    const a = screen.getByTestId("a").firstElementChild!;
    show(a, 0.9);
    expect(a.querySelector("video")).toBeNull();
    fireEvent.click(screen.getAllByLabelText("Play")[0]!);
    show(a, 0.9);
    expect(a.querySelector("video")).toBeTruthy();
  });
});
