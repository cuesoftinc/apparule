import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { clipSources, createRunwayClip, RUNWAY_CLIP } from "./runwayClip";

const SAFARI =
  "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15";
const CHROME =
  "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36";

// What the drawn frame holds: alpha at the four corners and in the centre column.
const frame = { corner: 0, figure: 255 };
// False while the video has presented no frame: a draw then lands nothing.
const shown = { presented: true };
let images: { src: string; onload: (() => void) | null }[] = [];

beforeEach(() => {
  vi.useFakeTimers();
  frame.corner = 0;
  frame.figure = 255;
  shown.presented = true;
  images = [];
  vi.spyOn(HTMLCanvasElement.prototype, "getContext").mockImplementation(() => {
    const pixels = { corner: 0, figure: 0 };
    return {
      globalCompositeOperation: "source-over",
      clearRect: () => {
        pixels.corner = 0;
        pixels.figure = 0;
      },
      drawImage: () => {
        if (!shown.presented) return;
        pixels.corner = frame.corner;
        pixels.figure = frame.figure;
      },
      getImageData: (_x: number, y: number, w: number, h: number) => {
        const data = new Uint8ClampedArray(w * h * 4);
        const centre = y > 20 && y < 800;
        for (let i = 3; i < data.length; i += 4)
          data[i] = centre ? pixels.figure : pixels.corner;
        return { data };
      },
    } as unknown as CanvasRenderingContext2D;
  });
  vi.spyOn(HTMLMediaElement.prototype, "load").mockImplementation(() => {});
  vi.stubGlobal(
    "Image",
    class {
      src = "";
      naturalWidth = 556;
      naturalHeight = 900;
      crossOrigin = "";
      onload: (() => void) | null = null;
      constructor() {
        images.push(this);
      }
    },
  );
});

afterEach(() => {
  vi.useRealTimers();
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
  document.body.innerHTML = "";
});

function setup(userAgent: string) {
  vi.stubGlobal("navigator", { userAgent });
  const onFrame = vi.fn();
  const clip = createRunwayClip(onFrame);
  const video = document.body.querySelector("video") as HTMLVideoElement;
  Object.defineProperty(video, "readyState", { value: 4, configurable: true });
  Object.defineProperty(video, "videoWidth", { value: 556 });
  Object.defineProperty(video, "videoHeight", { value: 900 });
  return { clip, video, onFrame };
}

const decoded = (video: HTMLVideoElement) =>
  video.dispatchEvent(new Event("loadeddata"));
const file = (video: HTMLVideoElement) =>
  new URL(video.src, "http://x").pathname;

describe("clipSources", () => {
  it("offers Safari the HEVC clip first and everyone else the VP9 clip", () => {
    expect(clipSources(SAFARI)).toEqual([RUNWAY_CLIP.mov, RUNWAY_CLIP.webm]);
    expect(clipSources(CHROME)).toEqual([RUNWAY_CLIP.webm]);
  });
});

describe("createRunwayClip", () => {
  it("keeps a source whose first frame has alpha and shows it", () => {
    const { clip, video, onFrame } = setup(SAFARI);
    expect(file(video)).toBe(RUNWAY_CLIP.mov);
    expect(clip.ready).toBe(false);
    decoded(video);
    expect(file(video)).toBe(RUNWAY_CLIP.mov);
    expect(clip.ready).toBe(true);
    expect(clip.still).toBe(false);
    expect(onFrame).toHaveBeenCalledTimes(1);
  });

  it("keeps the clip out of the page's way: attached, transparent, never hidden", () => {
    const { video } = setup(CHROME);
    expect(video.isConnected).toBe(true);
    expect(video.style.opacity).toBe("0");
    expect(video.style.visibility).toBe("");
    expect(video.style.display).toBe("");
    expect(video.style.pointerEvents).toBe("none");
  });

  it("drops the HEVC clip for the VP9 one when its first frame is opaque", () => {
    const { clip, video, onFrame } = setup(SAFARI);
    frame.corner = 255;
    decoded(video);
    expect(file(video)).toBe(RUNWAY_CLIP.webm);
    expect(clip.ready).toBe(false);
    expect(onFrame).not.toHaveBeenCalled();
    frame.corner = 0;
    decoded(video);
    expect(clip.ready).toBe(true);
    expect(clip.still).toBe(false);
  });

  it("never reads the last source's pixels as the next source's first frame", () => {
    const { clip, video } = setup(SAFARI);
    frame.corner = 255;
    decoded(video);
    expect(file(video)).toBe(RUNWAY_CLIP.webm);
    frame.corner = 0;
    shown.presented = false;
    decoded(video);
    expect(clip.still).toBe(false);
    expect(clip.ready).toBe(false);
    shown.presented = true;
    vi.advanceTimersByTime(100);
    expect(clip.ready).toBe(true);
    expect(clip.still).toBe(false);
  });

  it("shows the still frame where neither clip has alpha", () => {
    const { clip, video, onFrame } = setup(SAFARI);
    frame.corner = 255;
    decoded(video);
    decoded(video);
    expect(clip.still).toBe(true);
    expect(clip.ready).toBe(false);
    expect(video.getAttribute("src")).toBeNull();
    expect(images).toHaveLength(1);
    expect(images[0].src).toBe(RUNWAY_CLIP.still);
    images[0].onload?.();
    expect(clip.ready).toBe(true);
    expect(onFrame).toHaveBeenCalledTimes(1);
    video.currentTime = 0;
    clip.seek(3);
    expect(video.currentTime).toBe(0);
  });

  it("shows the still frame in a browser whose only clip lacks alpha", () => {
    const { clip, video } = setup(CHROME);
    frame.corner = 255;
    decoded(video);
    expect(clip.still).toBe(true);
    expect(images[0].src).toBe(RUNWAY_CLIP.still);
  });

  it("moves on when a source fails to play, down to the still frame", () => {
    const { clip, video } = setup(SAFARI);
    video.dispatchEvent(new Event("error"));
    expect(file(video)).toBe(RUNWAY_CLIP.webm);
    video.dispatchEvent(new Event("error"));
    expect(clip.still).toBe(true);
    video.dispatchEvent(new Event("error"));
    expect(images).toHaveLength(1);
  });

  it("repeats a draw that came out empty until a frame arrives", () => {
    const { clip, video } = setup(CHROME);
    frame.figure = 0;
    decoded(video);
    expect(clip.ready).toBe(false);
    vi.advanceTimersByTime(300);
    expect(clip.ready).toBe(false);
    frame.figure = 255;
    vi.advanceTimersByTime(100);
    expect(clip.ready).toBe(true);
  });

  it("holds a seek until the probe has read the first frame, then goes there", () => {
    const { clip, video } = setup(CHROME);
    clip.seek(2);
    expect(video.currentTime).toBe(0);
    decoded(video);
    expect(video.currentTime).toBe(2);
    expect(clip.ready).toBe(false);
    video.dispatchEvent(new Event("seeked"));
    expect(clip.ready).toBe(true);
    clip.seek(3);
    expect(video.currentTime).toBe(3);
  });

  it("removes its video and stops on dispose", () => {
    const { clip, video, onFrame } = setup(CHROME);
    frame.figure = 0;
    decoded(video);
    clip.dispose();
    expect(video.isConnected).toBe(false);
    frame.figure = 255;
    vi.advanceTimersByTime(1000);
    expect(onFrame).not.toHaveBeenCalled();
  });
});
