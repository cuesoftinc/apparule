import { afterEach, describe, expect, it, vi } from "vitest";

import { clipFrames, readClip } from "./clip";

const original = {
  createObjectURL: URL.createObjectURL,
  revokeObjectURL: URL.revokeObjectURL,
};

function stubObjectUrls(create: (blob: Blob) => string) {
  URL.createObjectURL = create;
  URL.revokeObjectURL = vi.fn();
}

afterEach(() => {
  URL.createObjectURL = original.createObjectURL;
  URL.revokeObjectURL = original.revokeObjectURL;
  vi.restoreAllMocks();
});

describe("clipFrames", () => {
  it("gives no frames for a file that is not a video, without loading it", async () => {
    const page = new Blob(["<script>alert(1)</script>"], { type: "text/html" });
    await expect(clipFrames(page, 3000, 4)).resolves.toEqual([]);
    await expect(clipFrames(new Blob(["x"]), 3000, 4)).resolves.toEqual([]);
  });

  it("refuses a video type outside the allow-list, without loading it", async () => {
    const created = vi.fn(() => "blob:never");
    stubObjectUrls(created);
    for (const type of ["video/x-evil", "video/", "videos/mp4", "VIDEO"]) {
      const file = new Blob(["x"], { type });
      await expect(clipFrames(file, 3000, 4)).resolves.toEqual([]);
    }
    expect(created).not.toHaveBeenCalled();
  });

  it("plays a copy typed from the allow-list, not the declared type", async () => {
    const made: Blob[] = [];
    stubObjectUrls((blob) => {
      made.push(blob);
      return "blob:test";
    });
    const real = document.createElement.bind(document);
    let video: HTMLVideoElement | undefined;
    vi.spyOn(document, "createElement").mockImplementation(((tag: string) => {
      const element = real(tag);
      if (tag === "video") video = element as HTMLVideoElement;
      return element;
    }) as typeof document.createElement);

    const file = new Blob(["x"], { type: " Video/WebM; codecs=vp9,opus" });
    const pending = clipFrames(file, 3000, 4);
    expect(made).toHaveLength(1);
    expect(made[0]!.type).toBe("video/webm");
    expect(made[0]!.size).toBe(file.size);
    expect(video?.getAttribute("src") ?? video?.src).toBe("blob:test");
    video?.dispatchEvent(new Event("error"));
    await expect(pending).resolves.toEqual([]);
  });
});

describe("readClip", () => {
  it("refuses a file that is not a video", async () => {
    const file = new File(["x"], "page.html", { type: "text/html" });
    await expect(readClip(file)).rejects.toThrow("could not be read");
  });
});
