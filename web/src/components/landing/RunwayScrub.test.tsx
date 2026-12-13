// @vitest-environment jsdom
import { render } from "@testing-library/react";
import { act } from "react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { RunwayScrub } from "./RunwayScrub";
import { RUNWAY_EVENTS } from "./runway-events";
import { revised } from "./media";

const EMERALD = RUNWAY_EVENTS.find((e) => e.art === "emerald")!.clip;

// the scroll position: the clip's start, where the time it should be at is the time it is at
vi.mock("./scenes/sceneManager", async (original) => ({
  ...(await original<typeof import("./scenes/sceneManager")>()),
  sceneProgress: () => 0,
}));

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
    vi.stubGlobal(
      "URL",
      Object.assign(URL, {
        createObjectURL: vi.fn(() => "blob:clip"),
        revokeObjectURL: vi.fn(),
      }),
    );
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
        clip={EMERALD}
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
      revised(`${EMERALD.dir}/${EMERALD.id}-480.webm`),
    );
    notify([{ isIntersecting: true }]);
    expect(fetchMock).toHaveBeenCalledTimes(1);
  });

  it("reports a frame as soon as the file's data loads at the clip's start, where no seek ever fires", async () => {
    fetchMock.mockResolvedValue({
      ok: true,
      blob: () => Promise.resolve(new Blob(["x"])),
    });
    const onFrame = vi.fn();
    const track = { current: document.createElement("section") };
    const stage = { current: document.createElement("div") };
    const { container } = render(
      <RunwayScrub
        clip={EMERALD}
        track={track}
        stage={stage}
        onFrame={onFrame}
        onFail={() => {}}
      />,
    );
    const video = container.querySelector("video")!;
    await act(async () => {
      notify([{ isIntersecting: true }]);
      await Promise.resolve();
      await Promise.resolve();
      await Promise.resolve();
    });
    expect(video.getAttribute("src")).toBe("blob:clip");
    expect(onFrame).not.toHaveBeenCalled();
    act(() => {
      video.dispatchEvent(new Event("loadeddata"));
    });
    expect(onFrame).toHaveBeenCalledTimes(1);
  });

  it("starts fetching a viewport and a half ahead", () => {
    const margins: string[] = [];
    vi.stubGlobal(
      "IntersectionObserver",
      class {
        constructor(cb: (e: Entry[]) => void, init?: IntersectionObserverInit) {
          notify = cb;
          margins.push(init?.rootMargin ?? "");
        }
        observe() {}
        disconnect() {}
        unobserve() {}
      },
    );
    const track = { current: document.createElement("section") };
    const stage = { current: document.createElement("div") };
    render(
      <RunwayScrub
        clip={EMERALD}
        track={track}
        stage={stage}
        onFrame={() => {}}
        onFail={() => {}}
      />,
    );
    expect(margins).toEqual(["150% 0px 150% 0px"]);
  });
});
