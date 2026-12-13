// Every control on the lane's pages says it is clickable [owner, 9 Nov 2026]:
// the pointer cursor, a hover state, a pressed state and a visible focus
// ring. This fails when one of the sign-in legal links, the 404 page's way
// home, the error page's Try Again and Back Home, the interrupted sign-in's
// Start Sign-In Again and Back to Sign In, a notification row, Follow Back,
// a toast's Undo or a sheet's Close loses any of the four.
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
async function expectStates(
  page: Page,
  target: Locator,
  surface = target,
  /** "focus": a control that leaves on a timer (a toast's action) is
   *  focused straight after a key press, which :focus-visible also takes
   *  for keyboard focus, instead of tabbing through the page to it. */
  reach: "tab" | "focus" = "tab",
) {
  await target.scrollIntoViewIfNeeded();
  // reach it with the keyboard, so :focus-visible applies
  const handle = await target.elementHandle();
  if (reach === "focus") {
    await page.keyboard.press("Shift");
    await handle!.evaluate((el) => (el as HTMLElement).focus());
  } else {
    await page.evaluate(() => (document.activeElement as HTMLElement)?.blur());
    for (let i = 0; i < 80; i += 1) {
      await page.keyboard.press("Tab");
      if (await handle!.evaluate((el) => el === document.activeElement)) break;
    }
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

async function signIn(page: Page) {
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
}

test("the error page's Try Again and Back Home", async ({ page }) => {
  await signIn(page);
  // a row the page cannot draw (no text) throws while rendering, so the
  // branded error boundary (app/error.tsx) takes the screen, in dev and in a build
  await page.route(/\/api\/mock\/v1\/notifications(\?|$)/, (route) =>
    route.request().method() === "GET"
      ? route.fulfill({
          json: {
            items: [
              {
                id: "n1",
                kind: "like",
                read_at: null,
                actor: { username: "x" },
              },
            ],
            next_cursor: null,
          },
        })
      : route.continue(),
  );
  await page.goto("/dashboard/notifications");
  await page.getByRole("heading", { name: "Something went wrong" }).waitFor();
  // the dev error badge is not part of the page
  await page.addStyleTag({ content: "nextjs-portal{display:none!important}" });
  await expectStates(page, page.getByRole("button", { name: "Try Again" }));
  await expectStates(page, page.getByRole("link", { name: "Back Home" }));
});

test("the interrupted sign-in's Start Sign-In Again and Back to Sign In", async ({
  page,
}) => {
  await page.goto("/auth/callback?error=access_denied");
  await page
    .getByRole("heading", { name: "Sign-in was interrupted" })
    .waitFor();
  await expectStates(
    page,
    page.getByRole("button", { name: "Start Sign-In Again" }),
  );
  await expectStates(page, page.getByRole("link", { name: "Back to Sign In" }));
});

test("a toast's Undo and a sheet's Close", async ({ page }) => {
  await signIn(page);
  const card = page.getByTestId("post-card").first();
  await card.getByRole("button", { name: "Repost" }).click();
  const undo = page.getByRole("button", { name: "Undo", exact: true });
  await undo.waitFor();
  await expectStates(page, undo, undo, "focus");
  await undo.click();
  await card.getByRole("button", { name: "More options" }).click();
  const close = page.getByRole("dialog").getByRole("button", { name: "Close" });
  await close.waitFor();
  await expectStates(page, close);
});
