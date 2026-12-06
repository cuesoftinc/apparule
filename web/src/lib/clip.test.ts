import { describe, expect, it } from "vitest";
import { clipFrames, localMediaUrl } from "@/lib/clip";

const BASE = "https://apparule.test/create";

describe("localMediaUrl", () => {
  it("lets a blob URL of this origin through", () => {
    expect(localMediaUrl("blob:https://apparule.test/3f2a-91", BASE)).toBe(
      "blob:https://apparule.test/3f2a-91",
    );
  });

  it("lets a URL on this origin through, resolved against the page", () => {
    expect(localMediaUrl("/media/clip.mp4?v=2#t=1", BASE)).toBe(
      "https://apparule.test/media/clip.mp4?v=2",
    );
    expect(localMediaUrl("https://apparule.test/a.mp4", BASE)).toBe(
      "https://apparule.test/a.mp4",
    );
  });

  it.each([
    "javascript:alert(1)",
    "JaVaScRiPt:alert(1)",
    "data:text/html,<script>alert(1)</script>",
    "https://evil.test/clip.mp4",
    "blob:https://evil.test/3f2a-91",
    "http://apparule.test/clip.mp4",
    "blob:not-a-url",
    "file:///etc/passwd",
  ])("refuses %s", (url) => {
    expect(() => localMediaUrl(url, BASE)).toThrow("could not be read");
  });
});

describe("clipFrames", () => {
  it("gives no frames for an address it will not play, without loading it", async () => {
    await expect(clipFrames("javascript:alert(1)", 3000, 4)).resolves.toEqual(
      [],
    );
    await expect(
      clipFrames("https://evil.test/clip.mp4", 3000, 4),
    ).resolves.toEqual([]);
  });
});
