// A reel's HLS stream plays in the browser (readyState >= 2, no media error).
// Chrome answers canPlayType "maybe" for HLS yet its native player refuses a
// BYTERANGE TS playlist, so every web video goes through hls.js there. The
// fixture mirrors production: v4 VOD playlist, EXT-X-BYTERANGE, absolute
// segment URLs on a second origin.
import { readFileSync } from "node:fs";
import path from "node:path";
import { expect, test } from "@playwright/test";
import { holdMockStore } from "./store-lock";

holdMockStore();

const FIXTURE = path.join(__dirname, "fixtures", "hls");
const VIDEO_ORIGIN = "https://video.apparule.com";
const CORS = {
  "access-control-allow-origin": "*",
  "access-control-allow-headers": "range",
  "access-control-expose-headers": "Content-Range, Content-Length",
};

test("a reel's HLS stream plays with no media error", async ({ page }) => {
  const ts = readFileSync(path.join(FIXTURE, "reel.bin"));
  const playlist = readFileSync(
    path.join(FIXTURE, "reel.m3u8"),
    "utf8",
  ).replace(/^reel\.ts$/gm, `${VIDEO_ORIGIN}/reel.bin?sig=1`);
  await page.route(`${VIDEO_ORIGIN}/**`, async (route) => {
    const req = route.request();
    if (req.method() === "OPTIONS")
      return route.fulfill({ status: 204, headers: CORS });
    if (req.url().includes("reel.bin")) {
      const m = /bytes=(\d+)-(\d+)/.exec(req.headers()["range"] ?? "");
      const body = m ? ts.subarray(Number(m[1]), Number(m[2]) + 1) : ts;
      return route.fulfill({
        status: m ? 206 : 200,
        headers: {
          ...CORS,
          "content-type": "video/mp2t",
          ...(m && {
            "content-range": `bytes ${m[1]}-${m[2]}/${ts.length}`,
          }),
        },
        body,
      });
    }
    return route.fulfill({
      headers: { ...CORS, "content-type": "application/vnd.apple.mpegurl" },
      body: playlist,
    });
  });
  // Give the first reel a ready stream; the mock store serves posters only.
  await page.route("**/v1/reels?*", async (route) => {
    const res = await route.fetch();
    const json = await res.json();
    for (const reel of json.data ?? json.items ?? []) {
      reel.playback = {
        ...reel.playback,
        state: "ready",
        manifest_url: `${VIDEO_ORIGIN}/master.m3u8`,
      };
    }
    await route.fulfill({ response: res, json });
  });

  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
  await page.goto("/dashboard/reels");

  const video = page.locator("video").first();
  await expect(video).toBeVisible();
  await expect
    .poll(() => video.evaluate((v: HTMLVideoElement) => v.readyState), {
      timeout: 20_000,
    })
    .toBeGreaterThanOrEqual(2);
  expect(await video.evaluate((v: HTMLVideoElement) => v.error)).toBeNull();
  await expect(page.getByText("Couldn't play this video")).toHaveCount(0);
});
