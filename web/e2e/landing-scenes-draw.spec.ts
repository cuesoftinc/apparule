// The two scroll scenes start and draw with the models the page ships (owner, 13 Dec 2026: the body
// models of v1.2.10 came in two parts, the scene code did not know them, and every browser showed
// "This device cannot draw the 3D scene."). Each scene is scrolled to; its canvas must take its
// drawing size and the fallback must never show. A start failure is printed from the console.
import { expect, test } from "@playwright/test";
import { newView, openLanding } from "./landing-guard-kit";

test("the garment and body scenes start and draw, never the cannot-draw fallback", async ({
  browser,
}) => {
  test.setTimeout(120_000);
  const { context, page } = await newView(
    browser,
    { name: "desktop 1440", width: 1440, height: 900 },
    "light",
  );
  const failures: string[] = [];
  page.on("console", (m) => {
    if (m.type() === "error" && /3D engine failed/.test(m.text()))
      failures.push(m.text());
  });
  await openLanding(page);

  const scenes = page.locator("[data-scene]");
  await expect(scenes).toHaveCount(2);
  for (const id of await scenes.evaluateAll((els) =>
    els.map((el) => el.getAttribute("data-scene")),
  )) {
    const scene = page.locator(`[data-scene="${id}"]`);
    await scene.scrollIntoViewIfNeeded();
    // a canvas the renderer has taken is sized to its box; an untouched one keeps the default 300 x 150
    await expect
      .poll(
        async () => {
          if (failures.length) return `failed: ${failures.join(" | ")}`;
          if (await scene.getByText("cannot draw the 3D scene").count())
            return "fallback shown";
          return scene
            .locator("canvas")
            .evaluate((c: HTMLCanvasElement) =>
              c.width > 300 ? "drawn" : `waiting ${c.width}x${c.height}`,
            );
        },
        { timeout: 60_000, message: `scene ${id}` },
      )
      .toBe("drawn");
  }
  expect(failures).toEqual([]);
  await context.close();
});
