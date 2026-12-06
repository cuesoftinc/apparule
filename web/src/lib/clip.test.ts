import { describe, expect, it } from "vitest";

import { clipFrames, readClip } from "./clip";

describe("clipFrames", () => {
  it("gives no frames for a file that is not a video, without loading it", async () => {
    const page = new Blob(["<script>alert(1)</script>"], { type: "text/html" });
    await expect(clipFrames(page, 3000, 4)).resolves.toEqual([]);
    await expect(clipFrames(new Blob(["x"]), 3000, 4)).resolves.toEqual([]);
  });
});

describe("readClip", () => {
  it("refuses a file that is not a video", async () => {
    const file = new File(["x"], "page.html", { type: "text/html" });
    await expect(readClip(file)).rejects.toThrow("could not be read");
  });
});
