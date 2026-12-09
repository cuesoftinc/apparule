// @vitest-environment node
// live-bg.json is what scripts/generate-live-phone-bg.mjs samples from the committed phone pictures and live-rects.json.
import { describe, expect, it } from "vitest";
import { sampleLiveBackgrounds } from "../../../../scripts/generate-live-phone-bg.mjs";
import committed from "./live-bg.json";
import rects from "./live-rects.json";

describe("the live phone patch backgrounds", () => {
  it("are the colours the phone pictures carry behind each patch", async () => {
    const sampled = await sampleLiveBackgrounds();
    expect(Object.keys(sampled).sort()).toEqual(Object.keys(rects).sort());
    expect(
      sampled,
      "live-bg.json is stale: run npm run generate:live-phone-bg",
    ).toEqual(committed);
  });
});
