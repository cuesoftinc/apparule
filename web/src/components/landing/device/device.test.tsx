import { act, fireEvent, render, screen } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { CLIPS, type Clip } from "../landing-clips";
import { FRAME, SCREEN } from "./DeviceFrame";
import { Device, playingNow } from "./Recording";
import { landingAsset } from "@/lib/landing-asset";

// The device frame and the recording player (spec C85 §1.7, §1.5).

type Callback = (entries: Partial<IntersectionObserverEntry>[]) => void;

class FakeObserver {
  static instances: FakeObserver[] = [];
  targets: Element[] = [];
  constructor(
    public callback: Callback,
    public options?: IntersectionObserverInit,
  ) {
    FakeObserver.instances.push(this);
  }
  observe(el: Element) {
    this.targets.push(el);
  }
  unobserve() {}
  disconnect() {}
}

function setMedia({ reduced = false } = {}) {
  vi.stubGlobal("matchMedia", (query: string) => ({
    matches: query.includes("reduce") ? reduced : false,
    media: query,
    addEventListener: () => {},
    removeEventListener: () => {},
  }));
}

/** Reports [ratio] visibility to every observer watching [device]. */
function seen(device: Element, ratio: number) {
  act(() => {
    for (const o of FakeObserver.instances)
      if (o.targets.includes(device))
        o.callback([
          {
            target: device,
            intersectionRatio: ratio,
            isIntersecting: ratio > 0,
          },
        ]);
  });
}

const RECORDED: Clip = { ...CLIPS.vault, stage: "recording" };
const SECOND: Clip = { ...CLIPS.orders, stage: "recording" };

let plays: HTMLVideoElement[] = [];

beforeEach(() => {
  FakeObserver.instances = [];
  plays = [];
  vi.stubGlobal("IntersectionObserver", FakeObserver);
  setMedia();
  // jsdom draws nothing: the light theme's layer is the one on screen.
  vi.spyOn(HTMLElement.prototype, "getClientRects").mockImplementation(
    function (this: HTMLElement) {
      const theme =
        this.closest("[data-ln-theme]")?.getAttribute("data-ln-theme");
      return (theme === "light" ? [{}] : []) as unknown as DOMRectList;
    },
  );
  vi.spyOn(HTMLMediaElement.prototype, "load").mockImplementation(() => {});
  vi.spyOn(HTMLMediaElement.prototype, "play").mockImplementation(function (
    this: HTMLMediaElement,
  ) {
    plays.push(this as HTMLVideoElement);
    Object.defineProperty(this, "paused", { value: false, configurable: true });
    this.dispatchEvent(new Event("playing"));
    return Promise.resolve();
  });
  vi.spyOn(HTMLMediaElement.prototype, "pause").mockImplementation(function (
    this: HTMLMediaElement,
  ) {
    Object.defineProperty(this, "paused", { value: true, configurable: true });
    this.dispatchEvent(new Event("pause"));
  });
});

afterEach(() => {
  vi.unstubAllGlobals();
  vi.restoreAllMocks();
});

describe("Device before a clip exists", () => {
  it("shows today's picture of the screen, cropped to the screen, in both themes, with no control", () => {
    const { container } = render(
      <Device clip={CLIPS["feed-android"]} size="pair" />,
    );
    const stills =
      container.querySelectorAll<HTMLImageElement>("img[data-still]");
    expect(stills).toHaveLength(2);
    expect(
      [...stills].map((img) =>
        img.closest("[data-ln-theme]")!.getAttribute("data-ln-theme"),
      ),
    ).toEqual(["light", "dark"]);
    for (const img of stills) {
      expect(img.getAttribute("src")).toMatch(
        /^\/landing\/phone-feed-(light|dark)\.w(411|822)\.webp\?v=[0-9a-f]{10}$/,
      );
      expect(img).toHaveAttribute("alt", CLIPS["feed-android"].alt);
      expect(img).toHaveAttribute("loading", "lazy");
      expect(parseFloat(img.style.width)).toBeCloseTo(
        (FRAME.width / SCREEN.width) * 100,
        1,
      );
    }
    expect(container.querySelector("video")).toBeNull();
    expect(container.querySelector("button")).toBeNull();
    // a still holds no empty control row under the device
    expect(container.querySelector("[data-device-controls]")).toBeNull();
  });

  it("shows A1's last frame once the clip is a still", () => {
    const { container } = render(
      <Device clip={{ ...CLIPS.vault, stage: "still" }} size="single" />,
    );
    expect(
      [...container.querySelectorAll("img[data-still]")].map((i) =>
        i.getAttribute("src"),
      ),
    ).toEqual([
      landingAsset("/landing/clips/vault-light-last.avif"),
      landingAsset("/landing/clips/vault-dark-last.avif"),
    ]);
  });
});

describe("Device with a recording", () => {
  it("is a muted inline video with no sources until it comes near, under its first-frame poster, with Play", () => {
    const { container } = render(<Device clip={RECORDED} size="single" />);
    const videos = container.querySelectorAll("video");
    expect(videos).toHaveLength(2);
    for (const video of videos) {
      expect(video.muted).toBe(true);
      expect(video).toHaveAttribute("playsinline");
      expect(video).toHaveAttribute("preload", "none");
      expect(video).toHaveAttribute("loop");
      expect(video).not.toHaveAttribute("autoplay");
      expect(video.querySelectorAll("source")).toHaveLength(0);
      expect(video).toHaveAttribute("aria-label", RECORDED.alt);
    }
    expect(
      container.querySelector("img[data-poster='first']")?.getAttribute("src"),
    ).toBe(landingAsset("/landing/clips/vault-light-first.avif"));
    expect(
      container.querySelector("img[data-poster='last']")?.className,
    ).toContain("motion-reduce:block");
    const control = screen.getByRole("button", { name: "Play" });
    expect(control).toHaveAccessibleDescription(RECORDED.alt);
  });

  it("attaches AV1 then H.264 sources to the shown theme only, once near", () => {
    const { container } = render(<Device clip={RECORDED} size="single" />);
    const device = container.querySelector("[data-device]")!;
    seen(device, 0.01);
    const [light, dark] = container.querySelectorAll("video");
    expect(
      [...light.querySelectorAll("source")].map((s) => s.getAttribute("src")),
    ).toEqual([
      landingAsset("/landing/clips/vault-light-512.webm"),
      landingAsset("/landing/clips/vault-light-512.mp4"),
    ]);
    expect(dark.querySelectorAll("source")).toHaveLength(0);
  });

  it("plays at 60% visible, pauses below 20% and resumes, and has no Replay", () => {
    const { container } = render(<Device clip={RECORDED} size="single" />);
    const device = container.querySelector("[data-device]")!;
    const [video] = container.querySelectorAll("video");
    seen(device, 0.3);
    expect(plays).toHaveLength(0);
    seen(device, 0.6);
    expect(plays).toHaveLength(1);
    expect(screen.getByRole("button", { name: "Pause" })).toBeTruthy();
    expect(video.className).toContain("opacity-100");
    seen(device, 0.1);
    expect(screen.getByRole("button", { name: "Play" })).toBeTruthy();
    seen(device, 0.7);
    expect(plays).toHaveLength(2);
    expect(screen.queryByRole("button", { name: "Replay" })).toBeNull();
  });

  it("a viewer's Pause holds, even when the device comes back into view", () => {
    const { container } = render(<Device clip={RECORDED} size="single" />);
    const device = container.querySelector("[data-device]")!;
    seen(device, 0.9);
    fireEvent.click(screen.getByRole("button", { name: "Pause" }));
    seen(device, 0.1);
    seen(device, 0.9);
    expect(plays).toHaveLength(1);
  });

  it("plays one recording at a time on the whole page", () => {
    const { container } = render(
      <>
        <Device clip={RECORDED} size="single" />
        <Device clip={SECOND} size="single" />
      </>,
    );
    const [a, b] = container.querySelectorAll("[data-device]");
    seen(a, 0.9);
    seen(b, 0.9);
    const videos = container.querySelectorAll("video");
    expect(videos[0].paused).toBe(true);
    expect(videos[2].paused).toBe(false);
  });

  it("the devices of a group play together, and another group takes the page's one turn", () => {
    const { container } = render(
      <>
        <Device clip={RECORDED} size="pair" group="pair" />
        <Device clip={SECOND} size="pair" group="pair" />
        <Device clip={RECORDED} size="pair" group="other" />
      </>,
    );
    const [left, right, other] = container.querySelectorAll("[data-device]");
    seen(left, 0.9);
    seen(right, 0.9);
    expect(plays.map((v) => v.closest("[data-device]"))).toEqual([left, right]);
    expect(playingNow()).toBe(true);
    seen(other, 0.9);
    expect(plays.map((v) => v.closest("[data-device]"))).toEqual([
      left,
      right,
      other,
    ]);
    expect(left.querySelector("video")!.paused).toBe(true);
    expect(right.querySelector("video")!.paused).toBe(true);
  });

  it("shows the control on hover and focus only, in every state, and for a tap on a screen that cannot hover", () => {
    const { container } = render(<Device clip={RECORDED} size="single" />);
    const device = container.querySelector("[data-device]")!;
    seen(device, 0.9);
    const control = screen.getByRole("button", { name: "Pause" });
    expect(control.className).toContain("opacity-0");
    expect(control.className).toContain("group-hover/device:opacity-100");
    expect(control.className).toContain("focus-visible:opacity-100");
    expect(control.className).not.toContain("hover:none");
    // paused by the viewer, it is hidden again until hover or focus
    fireEvent.click(control);
    const paused = screen.getByRole("button", { name: "Play" });
    expect(paused.className).toContain("opacity-0");
    expect(paused).not.toHaveAttribute("data-tapped");
    // a touch release on the device shows it for 3 s; a mouse release does not
    vi.useFakeTimers();
    fireEvent.pointerUp(device, { pointerType: "mouse" });
    expect(paused).not.toHaveAttribute("data-tapped");
    fireEvent.pointerUp(device, { pointerType: "touch" });
    expect(paused).toHaveAttribute("data-tapped");
    act(() => {
      vi.advanceTimersByTime(3100);
    });
    expect(paused).not.toHaveAttribute("data-tapped");
    vi.useRealTimers();
  });

  it("never autoplays under Reduce Motion, and plays on Play", () => {
    setMedia({ reduced: true });
    const { container } = render(<Device clip={RECORDED} size="single" />);
    const device = container.querySelector("[data-device]")!;
    seen(device, 1);
    expect(plays).toHaveLength(0);
    expect(container.querySelector("video source")).toBeNull();
    expect(screen.getByRole("button", { name: "Play" }).className).toContain(
      "opacity-0",
    );
    fireEvent.click(screen.getByRole("button", { name: "Play" }));
    expect(plays).toHaveLength(1);
    expect(container.querySelector("video source")).not.toBeNull();
  });

  it("loads nothing on a slow connection until Play is pressed", () => {
    Object.defineProperty(navigator, "connection", {
      value: { saveData: true },
      configurable: true,
    });
    const { container } = render(<Device clip={RECORDED} size="single" />);
    seen(container.querySelector("[data-device]")!, 1);
    expect(container.querySelector("video source")).toBeNull();
    expect(plays).toHaveLength(0);
    fireEvent.click(screen.getByRole("button", { name: "Play" }));
    expect(plays).toHaveLength(1);
    Object.defineProperty(navigator, "connection", {
      value: undefined,
      configurable: true,
    });
  });
});
