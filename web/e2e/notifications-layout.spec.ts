// Notifications on every width (Figma Notifications 958:24881): the avatars
// line up with the section heads and the page title, because the unread dot
// sits in the row's left inset; an unread row is the dot, never a tinted
// card; only the row open in the pane is tinted; the thumb opens the row.
// This fails when the dot pushes the avatars off the title edge or when the
// unread rows turn back into a stack of tinted cards. From 880 the list and
// the post pane fill the content column edge to edge, as Orders does: the
// pane is the post's width (at most 470) on the content's right edge, 32 px
// from the list, and the list takes the rest; this fails on an empty band
// between them or beside the pane, and on a follow row that wraps at 1280
// and up because the list was left narrow.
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

for (const vp of [
  { width: 1440, height: 900 },
  { width: 1280, height: 800 },
  { width: 1024, height: 768 },
  { width: 880, height: 900 },
]) {
  for (const state of ["default", "loading"] as const) {
    test(`list and pane fill the content column at ${vp.width}, ${state}`, async ({
      page,
    }) => {
      await page.setViewportSize(vp);
      await withFollowRow(page);
      await page.goto("/signin");
      await page.getByRole("button", { name: /continue with google/i }).click();
      await page.waitForURL("**/dashboard");
      if (state === "loading") {
        await page.route("**/api/mock/v1/notifications", () => {});
      }
      await page.goto("/dashboard/notifications");
      if (state === "loading") {
        await page
          .getByTestId("notifications-list")
          .locator('[aria-busy="true"]')
          .first()
          .waitFor();
      } else {
        await page
          .getByTestId("notifications-list")
          .locator("li > [data-kind]")
          .first()
          .waitFor();
        await page
          .getByTestId("notifications-pane")
          .locator("article[data-testid=post-card]")
          .first()
          .waitFor();
      }
      const m = await page.evaluate(() => {
        const box = (sel: string) => {
          const r = document.querySelector(sel)!.getBoundingClientRect();
          return { left: r.left, right: r.right, width: r.width };
        };
        const follow = document.querySelector(
          '[data-testid="notifications-list"] [data-kind="follow"] button span.block',
        );
        let lines = 0;
        if (follow) {
          const lh = parseFloat(getComputedStyle(follow).lineHeight);
          lines = Math.round(follow.getBoundingClientRect().height / lh);
        }
        return {
          content: box("[data-page-content]"),
          list: box('[data-testid="notifications-list"]'),
          pane: box('[data-testid="notifications-pane"]'),
          lines,
        };
      });
      const room = m.content.width;
      expect(Math.abs(m.list.left - (m.content.left - 16))).toBeLessThanOrEqual(
        1,
      );
      expect(Math.abs(m.pane.right - m.content.right)).toBeLessThanOrEqual(1);
      expect(Math.abs(m.pane.left - m.list.right - 32)).toBeLessThanOrEqual(1);
      expect(
        Math.abs(m.pane.width - Math.min(470, room - 32 - 320)),
      ).toBeLessThanOrEqual(1);
      if (state === "default" && vp.width >= 1280) {
        expect(m.lines, "the follow row reads on one line").toBe(1);
      }
    });
  }
}
