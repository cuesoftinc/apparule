// hls.js plays an m3u8 where the browser cannot, with the playlist's URLs untouched.
import { render } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";

const hls = vi.hoisted(() => {
  const instances: {
    loadSource: ReturnType<typeof vi.fn>;
    attachMedia: ReturnType<typeof vi.fn>;
    destroy: ReturnType<typeof vi.fn>;
  }[] = [];
  class Hls {
    static isSupported = () => true;
    static Events = { ERROR: "hlsError" };
    static ErrorTypes = { MEDIA_ERROR: "mediaError" };
    loadSource = vi.fn();
    attachMedia = vi.fn();
    destroy = vi.fn();
    on = vi.fn();
    recoverMediaError = vi.fn();
    constructor() {
      instances.push(this);
    }
  }
  return { Hls, instances };
});
vi.mock("hls.js", () => ({ default: hls.Hls }));

import { HlsVideo } from "./HlsVideo";

const MANIFEST = "https://api.example/api/v1/hls/p/1.sig/master.m3u8?x=1";

beforeEach(() => {
  hls.instances.length = 0;
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
  vi.spyOn(HTMLMediaElement.prototype, "load").mockImplementation(() => {});
});

describe("HlsVideo", () => {
  it("sets the manifest as the source on WebKit, which plays HLS natively", () => {
    vi.spyOn(HTMLMediaElement.prototype, "canPlayType").mockReturnValue(
      "maybe",
    );
    vi.spyOn(navigator, "userAgent", "get").mockReturnValue(
      "Mozilla/5.0 (Macintosh) AppleWebKit/605.1.15 Version/18.0 Safari/605.1.15",
    );
    vi.stubGlobal("MediaSource", class {});
    const { container } = render(<HlsVideo manifest={MANIFEST} />);
    expect(container.querySelector("video")?.getAttribute("src")).toBe(
      MANIFEST,
    );
    expect(hls.instances).toHaveLength(0);
  });

  it("uses hls.js on Chrome although canPlayType says maybe", async () => {
    vi.spyOn(HTMLMediaElement.prototype, "canPlayType").mockReturnValue(
      "maybe",
    );
    vi.spyOn(navigator, "userAgent", "get").mockReturnValue(
      "Mozilla/5.0 (Macintosh) AppleWebKit/537.36 Chrome/159.0.0.0 Safari/537.36",
    );
    vi.stubGlobal("MediaSource", class {});
    const { container } = render(<HlsVideo manifest={MANIFEST} />);
    await vi.waitFor(() => expect(hls.instances).toHaveLength(1));
    expect(container.querySelector("video")?.getAttribute("src")).toBeNull();
  });

  it("loads it through hls.js elsewhere and destroys the player on unmount", async () => {
    vi.spyOn(HTMLMediaElement.prototype, "canPlayType").mockReturnValue("");
    const { container, unmount } = render(<HlsVideo manifest={MANIFEST} />);
    await vi.waitFor(() => expect(hls.instances).toHaveLength(1));
    const [player] = hls.instances;
    expect(player.loadSource).toHaveBeenCalledWith(MANIFEST);
    expect(player.attachMedia).toHaveBeenCalledWith(
      container.querySelector("video"),
    );
    unmount();
    expect(player.destroy).toHaveBeenCalledTimes(1);
  });
});
