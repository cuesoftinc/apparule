// @vitest-environment jsdom
import { render } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { RunwayScrub } from "./RunwayScrub";

type Entry = { isIntersecting: boolean };
let notify: (entries: Entry[]) => void = () => {};

describe("RunwayScrub", () => {
  const fetchMock = vi.fn();
  beforeEach(() => {
    fetchMock.mockReset();
    fetchMock.mockReturnValue(new Promise(() => {}));
    vi.stubGlobal("fetch", fetchMock);
    vi.stubGlobal(
      "IntersectionObserver",
      class {
        constructor(cb: (e: Entry[]) => void) {
          notify = cb;
        }
        observe() {}
        disconnect() {}
        unobserve() {}
      },
    );
    vi.stubGlobal("URL", Object.assign(URL, { createObjectURL: vi.fn() }));
    HTMLMediaElement.prototype.load = vi.fn();
    HTMLMediaElement.prototype.canPlayType = () => "probably";
    vi.stubGlobal("requestAnimationFrame", () => 1);
  });
  afterEach(() => vi.unstubAllGlobals());

  it("is a silent inline video the page hides from assistive tech, with no file asked for until the scene is near", () => {
    const track = { current: document.createElement("section") };
    const stage = { current: document.createElement("div") };
    const { container } = render(
      <RunwayScrub
        track={track}
        stage={stage}
        onFrame={() => {}}
        onFail={() => {}}
      />,
    );
    const video = container.querySelector("video")!;
    expect(video.muted).toBe(true);
    expect(video.getAttribute("playsinline")).not.toBeNull();
    expect(video.hasAttribute("controls")).toBe(false);
    expect(video.getAttribute("aria-hidden")).toBe("true");
    expect(fetchMock).not.toHaveBeenCalled();
    notify([{ isIntersecting: true }]);
    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(fetchMock.mock.calls[0][0]).toBe(
      "/landing/runway/runway-scrub-480.webm",
    );
    notify([{ isIntersecting: true }]);
    expect(fetchMock).toHaveBeenCalledTimes(1);
  });
});
