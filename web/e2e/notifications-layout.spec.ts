// Notifications on every width (Figma Notifications 958:24881): the avatars
// line up with the section heads and the page title, because the unread dot
// sits in the row's left inset; an unread row is the dot, never a tinted
// card; only the row open in the pane is tinted; the thumb opens the row.
// This fails when the dot pushes the avatars off the title edge or when the
// unread rows turn back into a stack of tinted cards.
import { expect, test } from "@playwright/test";
import { withFollowRow } from "./notification-rows";

for (const vp of [
  { width: 1440, height: 900 },
  { width: 1024, height: 768 },
  { width: 834, height: 1194 },
  { width: 744, height: 1133 },
  { width: 393, height: 852 },
]) {
  test(`rows line up with the title at ${vp.width}`, async ({ page }) => {
    await page.setViewportSize(vp);
    await withFollowRow(page);
    await page.goto("/signin");
    await page.getByRole("button", { name: /continue with google/i }).click();
    await page.waitForURL("**/dashboard");
    await page.goto("/dashboard/notifications");
    const list = page.getByTestId("notifications-list");
    await list.locator("li > [data-kind]").first().waitFor();
    const m = await page.evaluate(() => {
      const left = (el: Element | null) =>
        el ? el.getBoundingClientRect().left : NaN;
      const rows = [
        ...document.querySelectorAll(
          '[data-testid="notifications-list"] li > [data-kind]',
        ),
      ];
      const avatars = rows.map((r) => left(r.querySelector("[data-size]")));
      const textLeft = (el: Element) => {
        const range = document.createRange();
        range.selectNodeContents(el);
        return range.getBoundingClientRect().left;
      };
      const heads = [
        ...document.querySelectorAll('[data-testid="notifications-list"] h2'),
      ].map(textLeft);
      const unread = rows.filter((r) => r.hasAttribute("data-unread"));
      return {
        title: textLeft(document.querySelector("[data-page-header] h1")!),
        avatars,
        heads,
        unreadTinted: unread.filter(
          (r) =>
            !r.hasAttribute("data-selected") &&
            getComputedStyle(r).backgroundColor !== "rgba(0, 0, 0, 0)",
        ).length,
        unread: unread.length,
      };
    });
    expect(m.avatars.length).toBeGreaterThan(3);
    expect(m.unread).toBeGreaterThan(0);
    expect(m.unreadTinted).toBe(0);
    const edge = vp.width >= 744 ? m.title : 16;
    for (const x of [...m.avatars, ...m.heads]) {
      expect(Math.abs(x - edge)).toBeLessThanOrEqual(1);
    }
  });
}
