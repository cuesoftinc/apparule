// Notifications on every width (Figma Notifications 958:24881): the avatars
// line up with the section heads and the page title, because the unread dot
// sits in the row's left inset; an unread row is the dot, never a tinted
// card; only the row open in the pane is tinted; the thumb opens the row.
// This fails when the dot pushes the avatars off the title edge or when the
// unread rows turn back into a stack of tinted cards. From 880 the list and
// the post pane follow Orders' recipe, measured against Orders itself at the
// same width: each keeps the 16 px inset it bleeds past the content edge, so
// the list's content ends as far from the pane's content as in Orders (64)
// and the pane's content ends where Orders' does, on the content's right
// edge; the pane is the post's width (at most 470). This fails on a pane
// drawn flush with no inset, on a gap that differs from Orders', on an empty
// band, and on a follow row that wraps at 1280 and up. A list with no post
// row has no pane at all (no empty half page).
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
        paneless:
          document
            .querySelector('[data-testid="notifications-frame"]')
            ?.hasAttribute("data-paneless") ?? false,
        column:
          document.querySelector("[data-page-content]")?.getBoundingClientRect()
            .width ?? NaN,
        listWidth: document
          .querySelector('[data-testid="notifications-list"]')!
          .getBoundingClientRect().width,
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
    // the list is one card column (630 wide at most, C121), centred in the
    // content column: its rows start (column - 630) / 2 in from the title
    // (beside a pane, from 880, the list keeps its bleed at the title edge)
    const centred = vp.width < 880 || m.paneless;
    const edge =
      vp.width >= 744
        ? m.title + (centred ? Math.max(0, (m.column - 630) / 2) : 0)
        : 16;
    if (vp.width >= 744) expect(m.listWidth).toBeLessThanOrEqual(662 + 1);
    for (const x of [...m.avatars, ...m.heads]) {
      expect(Math.abs(x - edge)).toBeLessThanOrEqual(1);
    }
  });
}

async function signIn(page: import("@playwright/test").Page) {
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
}

for (const vp of [
  { width: 1440, height: 900 },
  { width: 1280, height: 800 },
  { width: 1024, height: 768 },
  { width: 880, height: 900 },
]) {
  for (const state of ["default", "loading"] as const) {
    test(`list and pane follow Orders at ${vp.width}, ${state}`, async ({
      page,
    }) => {
      await page.setViewportSize(vp);
      await withFollowRow(page);
      await signIn(page);
      // Orders at the same width: the sibling list-and-detail page
      await page.goto("/dashboard/orders");
      await page
        .getByTestId("orders-pane-slot")
        .locator("[data-pane-header] + div")
        .first()
        .waitFor();
      const orders = await page.evaluate(() => {
        // an element's box less its padding
        const contentBox = (el: Element) => {
          const r = el.getBoundingClientRect();
          const cs = getComputedStyle(el);
          return {
            left: r.left + parseFloat(cs.paddingLeft),
            right: r.right - parseFloat(cs.paddingRight),
          };
        };
        const list = document
          .querySelector('[data-testid="orders-list-pane"]')!
          .getBoundingClientRect();
        const pane = contentBox(
          document.querySelector(
            '[data-testid="orders-pane-slot"] [data-pane-header] + div',
          )!,
        );
        return { listContentRight: list.right - 16, pane };
      });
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
        const contentBox = (el: Element) => {
          const r = el.getBoundingClientRect();
          const cs = getComputedStyle(el);
          return {
            left: r.left + parseFloat(cs.paddingLeft),
            right: r.right - parseFloat(cs.paddingRight),
          };
        };
        const follow = document.querySelector(
          '[data-testid="notifications-list"] [data-kind="follow"] button span.block',
        );
        let lines = 0;
        if (follow) {
          const lh = parseFloat(getComputedStyle(follow).lineHeight);
          lines = Math.round(follow.getBoundingClientRect().height / lh);
        }
        const content = document
          .querySelector("[data-page-content]")!
          .getBoundingClientRect();
        const list = document
          .querySelector('[data-testid="notifications-list"]')!
          .getBoundingClientRect();
        const pane = document.querySelector(
          '[data-testid="notifications-pane"]',
        )!;
        // the post, or its skeleton while loading
        const post = pane.firstElementChild!.getBoundingClientRect();
        // the right end of the rows' visible content (thumbs, Follow Back)
        const ends = [
          ...document.querySelectorAll(
            '[data-testid="notifications-list"] li > [data-kind] > *',
          ),
        ].map((el) => el.getBoundingClientRect().right);
        return {
          content: { left: content.left, right: content.right },
          list: { left: list.left, right: list.right },
          pane: contentBox(pane),
          post: { left: post.left, right: post.right, width: post.width },
          rowEnd: ends.length ? Math.max(...ends) : null,
          lines,
        };
      });
      const listContentRight = m.list.right - 16;
      expect(Math.abs(m.list.left - (m.content.left - 16))).toBeLessThanOrEqual(
        1,
      );
      // the same gap between the two panes' content as Orders (64)
      const gap = m.pane.left - listContentRight;
      const ordersGap = orders.pane.left - orders.listContentRight;
      expect(Math.abs(ordersGap - 64), "Orders' gap").toBeLessThanOrEqual(1);
      expect(
        Math.abs(gap - ordersGap),
        "the gap Orders keeps",
      ).toBeLessThanOrEqual(1);
      // the pane's content ends where Orders' does: on the content edge
      expect(Math.abs(m.pane.right - orders.pane.right)).toBeLessThanOrEqual(1);
      expect(Math.abs(m.pane.right - m.content.right)).toBeLessThanOrEqual(1);
      // the post sits inside the pane's inset, its own width
      expect(m.post.left).toBeGreaterThanOrEqual(m.pane.left - 1);
      expect(m.post.right).toBeLessThanOrEqual(m.pane.right + 1);
      const room = m.content.right - m.content.left;
      expect(
        Math.abs(m.post.width - Math.min(470, room - 64 - 320 + 16)),
      ).toBeLessThanOrEqual(1);
      if (m.rowEnd !== null) {
        expect(m.rowEnd).toBeLessThanOrEqual(listContentRight + 1);
      }
      if (state === "default" && vp.width >= 1280) {
        expect(m.lines, "the follow row reads on one line").toBe(1);
      }
    });
  }
}

test("with no row that opens a post there is no pane, and the list fills the column", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.route("**/api/mock/v1/notifications", async (route) => {
    if (route.request().method() !== "GET") return route.continue();
    return route.fulfill({
      json: {
        items: [
          {
            id: "ntf-follow-only",
            account_id: "acc-kiki",
            kind: "follow",
            payload_ref: "funmi.b",
            text: "funmi.b started following you",
            actor: { username: "funmi.b", avatar_url: null },
            thumb_url: null,
            read_at: null,
            created_at: new Date().toISOString(),
          },
        ],
        next_cursor: null,
      },
    });
  });
  await signIn(page);
  await page.goto("/dashboard/notifications");
  await page
    .getByTestId("notifications-list")
    .locator("li > [data-kind]")
    .first()
    .waitFor();
  await expect(page.getByTestId("notifications-pane")).toHaveCount(0);
  await expect(page.getByText("Select a Notification")).toHaveCount(0);
  const m = await page.evaluate(() => ({
    content: document
      .querySelector("[data-page-content]")!
      .getBoundingClientRect()
      .toJSON(),
    list: document
      .querySelector('[data-testid="notifications-list"]')!
      .getBoundingClientRect()
      .toJSON(),
  }));
  expect(Math.abs(m.list.left - (m.content.left - 16))).toBeLessThanOrEqual(1);
  expect(Math.abs(m.list.right - (m.content.right + 16))).toBeLessThanOrEqual(
    1,
  );
});
