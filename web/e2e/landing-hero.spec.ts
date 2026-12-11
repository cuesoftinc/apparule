// P2, the hero's film (the Runway Walk of the Runway Tile): it plays once,
// muted and inline with no loop, holds its last frame and offers Replay; and
// under Reduce Motion it shows its poster and Play and never starts. The hero's
// size and place are landing-hero-first-screen's; its cards are
// landing-grid's.
import { expect, test } from "@playwright/test";
import { EDITION, VIEWS, newView, openLanding } from "./landing-guard-kit";
import { noWebGL } from "./slideshow-helpers";

test(`P2 ${EDITION}: the film plays once, muted and inline, holds its last frame and offers Replay`, async ({
  browser,
}) => {
  const { context, page } = await newView(browser, VIEWS[1440], "light");
  await noWebGL(page);
  await openLanding(page);
  const video = page.locator("#top video[data-testid='runway-video']");
  const play = page.locator("#top [data-testid='runway-play']");
  expect(await video.getAttribute("loop")).toBeNull();
  expect(await video.evaluate((v: HTMLVideoElement) => v.muted)).toBe(true);
  expect(await video.getAttribute("playsinline")).not.toBeNull();
  await expect(play).toHaveAccessibleName("Pause Runway Walk", {
    timeout: 10_000,
  });
  // skip to the last half second, then let it play out
  await video.evaluate((v: HTMLVideoElement) => {
    v.currentTime = Math.max(0, v.duration - 0.5);
  });
  await expect(play).toHaveAccessibleName("Replay Runway Walk", {
    timeout: 10_000,
  });
  const end = await video.evaluate((v: HTMLVideoElement) => ({
    paused: v.paused,
    ended: v.ended,
    at: v.duration - v.currentTime,
  }));
  console.info(`P2 ${EDITION}: the film ended ${JSON.stringify(end)}`);
  expect(end.paused).toBe(true);
  expect(end.ended).toBe(true);
  expect(end.at).toBeLessThan(0.1);
  // it holds the last frame: nothing restarts it a second later
  await page.waitForTimeout(1000);
  expect(
    await video.evaluate((v: HTMLVideoElement) => [v.paused, v.ended]),
  ).toEqual([true, true]);
  // Replay plays it again from the start
  await play.click();
  await expect(play).toHaveAccessibleName("Pause Runway Walk");
  await context.close();
});

test(`P2 ${EDITION}: under Reduce Motion the film shows its poster and Play, and never starts`, async ({
  browser,
}) => {
  const { context, page } = await newView(browser, VIEWS[393], "light", {
    reducedMotion: "reduce",
  });
  await noWebGL(page);
  const poster = page.waitForResponse((r) =>
    r.url().endsWith("/landing/runway/hero-walk-first.avif"),
  );
  await openLanding(page);
  expect((await poster).status()).toBe(200);
  await page.waitForTimeout(1500);
  const video = page.locator("#top video[data-testid='runway-video']");
  expect(await video.getAttribute("poster")).toBe(
    "/landing/runway/hero-walk-first.avif",
  );
  expect(
    await video.evaluate((v: HTMLVideoElement) => [v.paused, v.currentTime]),
  ).toEqual([true, 0]);
  await expect(
    page.locator("#top [data-testid='runway-play']"),
  ).toHaveAccessibleName("Play Runway Walk");
  await context.close();
});
