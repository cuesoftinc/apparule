// Every control on the lane's pages says it is clickable [owner, 9 Nov 2026]:
// the pointer cursor, a hover state, a pressed state and a visible focus
// ring. This fails when one of the sign-in legal links, the 404 and error
// page ways home, a notification row or Follow Back loses any of the four.
import { expect, test, type Locator, type Page } from "@playwright/test";
import { withFollowRow } from "./notification-rows";

interface Look {
  cursor: string;
  color: string;
  background: string;
  opacity: string;
  transform: string;
  outline: string;
  ring: string;
}

const look = (el: Locator) =>
  el.evaluate((node): Look => {
    const s = getComputedStyle(node);
    return {
      cursor: s.cursor,
      color: s.color,
      background: s.backgroundColor,
      opacity: s.opacity,
      transform: s.transform,
      outline:
        s.outlineStyle !== "none" && parseFloat(s.outlineWidth) > 0
          ? `${s.outlineStyle} ${s.outlineWidth}`
          : "none",
      ring: s.boxShadow,
    };
  });

const painted = (l: Look) =>
  [l.color, l.background, l.opacity, l.transform].join(" | ");

/**
 * `target` is the control; `surface` is what paints its hover and pressed
 * states when that is an ancestor (a notification row paints the row).
 */
async function expectStates(page: Page, target: Locator, surface = target) {
  await target.scrollIntoViewIfNeeded();
  // reach it with the keyboard, so :focus-visible applies
  const handle = await target.elementHandle();
  await page.evaluate(() => (document.activeElement as HTMLElement)?.blur());
  for (let i = 0; i < 80; i += 1) {
    await page.keyboard.press("Tab");
    if (await handle!.evaluate((el) => el === document.activeElement)) break;
  }
  expect(
    await handle!.evaluate((el) => el === document.activeElement),
    "the keyboard reaches it",
  ).toBe(true);
  const focused = await look(target);
  expect(
    focused.outline !== "none" || focused.ring !== "none",
    "a visible focus ring",
  ).toBe(true);
  await target.blur();
  await page.mouse.move(0, 0);
  await page.waitForTimeout(200);
  const rest = await look(surface);
  expect((await look(target)).cursor).toBe("pointer");
  await target.hover();
  await page.waitForTimeout(200);
  const hover = await look(surface);
  expect(painted(hover), "a hover state").not.toBe(painted(rest));
  await page.mouse.down();
  await page.waitForTimeout(200);
  const pressed = await look(surface);
  // leave before letting go, so the press does not open the link
  await page.mouse.move(0, 0);
  await page.mouse.up();
  expect(painted(pressed), "a pressed state").not.toBe(painted(rest));
}

test.use({ viewport: { width: 1440, height: 900 } });

test("the sign-in legal links", async ({ page }) => {
  await page.goto("/signin");
  for (const name of ["Terms", "Privacy Policy"]) {
    await expectStates(page, page.getByRole("link", { name, exact: true }));
  }
});

test("the 404 way home", async ({ page }) => {
  await page.goto("/no-such-page");
  await expectStates(
    page,
    page.getByRole("link", { name: "Back to Apparule" }),
  );
});

test("a notification row and Follow Back", async ({ page }) => {
  await withFollowRow(page);
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
  await page.goto("/dashboard/notifications");
  const list = page.getByTestId("notifications-list");
  const row = list.locator("li > [data-kind]:not([data-selected])").nth(1);
  await row.waitFor();
  await expectStates(page, row.locator("button").first(), row);
  await expectStates(
    page,
    list.getByRole("button", { name: "Follow Back" }).first(),
  );
});
