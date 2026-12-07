// Messages is designed for the screen it is on [7 Dec 2026]: "it's like you
// didn't take time to really design the platform for each screen size". The
// Messages frame (components/dashboard/messages/messages-frame.ts) is the
// edge-to-edge split variant of the page scaffold, as the Figma Web Messages
// master and Instagram's web inbox draw it. This fails when the frame is a
// column centred between empty bands, when the inbox is not 340 (400 from
// 1280) beside the open pane from 880, when 744 to 879 shows two panes, when
// the title is not left-aligned 16 px in on the scaffold's title line, when
// the chat bar is off that line or keeps its back arrow beside the inbox,
// or when an empty, error or no-access state is not centred in the space its
// pane leaves under its bars.
import { expect, test, type Page, type Route } from "@playwright/test";

const RAIL = 72;
const SPLIT = 880;
const listWidth = (w: number) => (w >= 1280 ? 400 : 340);
/** The scaffold's title centre line: 16 + 28 at md, 24 + 28 from lg. */
const titleCentre = (w: number) => (w >= 1024 ? 52 : 44);

const WIDTHS = [1440, 1280, 1024, 880, 834, 744] as const;

async function signIn(page: Page) {
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
}

const fail = (route: Route) =>
  route.fulfill({
    status: 500,
    json: { error: { code: "internal", message: "boom" } },
  });
const none = (route: Route) =>
  route.fulfill({ json: { items: [], next_cursor: null } });

interface Box {
  left: number;
  right: number;
  top: number;
  bottom: number;
  width: number;
  height: number;
}

interface Reading {
  main: Box;
  frame: Box;
  list: Box | null;
  detail: Box | null;
  title: Box | null;
  bars: Box[];
  chatBar: Box | null;
  backVisible: boolean;
  states: { area: Box; block: Box; above: number }[];
}

const read = (page: Page) =>
  page.evaluate((): Reading => {
    const box = (el: Element | null | undefined): Box | null => {
      if (!el) return null;
      const r = el.getBoundingClientRect();
      if (r.width < 1 || r.height < 1) return null;
      return {
        left: r.left,
        right: r.right,
        top: r.top,
        bottom: r.bottom,
        width: r.width,
        height: r.height,
      };
    };
    const q = (s: string) => document.querySelector(s);
    const chat = q('[data-testid="chat-pane"] section > header');
    const back = q(
      '[data-testid="chat-pane"] section > header button[aria-label="Back"]',
    );
    const states = [...document.querySelectorAll("[data-messages-state]")]
      .map((el) => {
        const area = box(el);
        const block = box(el.firstElementChild);
        if (!area || !block) return null;
        // what sits above the state in its pane: its bar or toolbar
        const prev =
          el.previousElementSibling ??
          el.parentElement?.previousElementSibling ??
          null;
        const bottom = prev ? prev.getBoundingClientRect().bottom : 0;
        // a pane beside it (the inbox next to the prompt) is not above it
        const above = bottom <= area.top + 2 ? bottom : 0;
        return { area, block, above };
      })
      .filter((s): s is NonNullable<typeof s> => s !== null);
    return {
      main: box(q("main"))!,
      frame: box(q("[data-messages-frame]"))!,
      list: box(q("[data-messages-list]")),
      detail: box(q("[data-messages-detail]")),
      title: box(q("[data-messages-bar] h1")),
      bars: [...document.querySelectorAll("[data-messages-bar]")]
        .map((el) => box(el))
        .filter((b): b is Box => b !== null),
      chatBar: box(chat),
      backVisible: !!back && back.getBoundingClientRect().width > 0,
      states,
    };
  });

type Scene = "inbox" | "chat" | "empty" | "error" | "requests-empty" | "bare";

function faults(width: number, scene: Scene, r: Reading): string[] {
  const out: string[] = [];
  const near = (a: number, b: number, tol = 1) => Math.abs(a - b) <= tol;
  if (!near(r.frame.left, r.main.left) || !near(r.frame.right, r.main.right))
    out.push(
      `the frame is ${Math.round(r.frame.width)} wide inside a ${Math.round(r.main.width)} main: a column with bands`,
    );
  if (!near(r.main.left, RAIL)) out.push(`main starts at ${r.main.left}`);
  const drillIn = scene === "chat" && width < SPLIT;
  if (!r.title) {
    if (!drillIn) out.push("no Messages title");
  } else {
    const edge = scene === "bare" || !r.list ? r.frame.left : r.list.left;
    if (!near(r.title.left, edge + 16))
      out.push(`the title starts ${r.title.left - edge} px in, not 16`);
    const cy = r.title.top + r.title.height / 2;
    if (!near(cy, titleCentre(width), 1.5))
      out.push(
        `the title centre is at ${cy}, the scaffold's at ${titleCentre(width)}`,
      );
  }
  if (scene !== "bare") {
    const split = width >= SPLIT;
    if (scene === "chat") {
      if (!r.detail) out.push("no chat pane");
      if (split && !r.list) out.push("the inbox is not beside the chat");
      if (!split && r.list) out.push("two panes under 880");
      if (r.chatBar) {
        const barTop = r.bars[0]?.top ?? null;
        if (split && barTop !== null && !near(r.chatBar.top, barTop))
          out.push(
            `the chat bar starts at ${r.chatBar.top}, the inbox bar at ${barTop}`,
          );
        if (!near(r.chatBar.height, 56))
          out.push(`chat bar ${r.chatBar.height} tall`);
      } else out.push("no chat bar");
      if (split && r.backVisible) out.push("a back arrow beside the inbox");
      if (!split && !r.backVisible)
        out.push("no back arrow on the drill-in chat");
    } else {
      if (!r.list) out.push("no inbox");
      if (split && !r.detail) out.push("no pane beside the inbox");
      if (!split && r.detail) out.push("two panes under 880");
    }
    if (split && r.list && !near(r.list.width, listWidth(width)))
      out.push(
        `inbox ${r.list.width} wide, the frame gives ${listWidth(width)}`,
      );
    if (!split && r.list && !near(r.list.width, r.frame.width))
      out.push(`the single inbox is ${r.list.width} of ${r.frame.width}`);
  }
  if (scene === "inbox" || scene === "chat") return out;
  if (r.states.length < 1) out.push("no state area");
  for (const s of r.states) {
    const cx = (s.area.left + s.area.right) / 2;
    const cy = (s.area.top + s.area.bottom) / 2;
    const bx = (s.block.left + s.block.right) / 2;
    const by = (s.block.top + s.block.bottom) / 2;
    if (!near(bx, cx, 2) || !near(by, cy, 2))
      out.push(
        `a state sits ${Math.round(bx - cx)} x, ${Math.round(by - cy)} y off the centre of its area`,
      );
    if (s.above && (s.area.top < s.above - 1 || s.area.top - s.above > 1))
      out.push(`a state area starts ${s.area.top - s.above} px under its bars`);
    if (s.area.bottom < r.frame.bottom - 1)
      out.push(
        `a state area ends ${r.frame.bottom - s.area.bottom} px short of the frame`,
      );
  }
  if (scene === "bare") {
    const s = r.states[0];
    if (s && !near(s.area.width, r.frame.width, 1))
      out.push(`the bare state area is ${s.area.width} of ${r.frame.width}`);
  }
  return out;
}

async function open(page: Page, scene: Scene) {
  if (scene === "error")
    await page.route("**/api/mock/v1/inbox?folder=primary**", fail);
  if (scene === "bare") {
    await page.route("**/api/mock/v1/inbox?folder=primary**", none);
    await page.route("**/api/mock/v1/inbox/unread", (route) =>
      route.fulfill({ json: { primary: 0, requests: 0 } }),
    );
  }
  if (scene === "requests-empty")
    await page.route("**/api/mock/v1/inbox?folder=requests**", none);
  await page.goto(
    scene === "chat" ? "/dashboard/messages/conv-nneka" : "/dashboard/messages",
  );
  if (scene === "chat")
    await expect(page.getByTestId("chat-pane").getByRole("log")).toBeVisible();
  else if (scene === "bare")
    await expect(page.getByText("No messages yet")).toBeVisible();
  else if (scene === "error")
    await expect(page.getByText("Couldn’t load your inbox")).toBeVisible();
  else {
    await expect(
      page.getByTestId("inbox-pane").getByRole("link").first(),
    ).toBeVisible();
    if (scene === "requests-empty") {
      await page.getByRole("tab", { name: "Requests" }).click();
      await expect(page.getByText("No requests")).toBeVisible();
    }
  }
  await page.waitForTimeout(400);
}

const SCENES: Scene[] = ["inbox", "chat", "error", "requests-empty", "bare"];

for (const width of WIDTHS) {
  test(`${width}: the Messages frame is designed for the width`, async ({
    browser,
  }) => {
    const touch = width < 1024;
    const context = await browser.newContext({
      viewport: { width, height: touch ? 1133 : 900 },
      hasTouch: touch,
      isMobile: touch,
    });
    test.setTimeout(150_000);
    const page = await context.newPage();
    await signIn(page);
    const found: string[] = [];
    for (const scene of SCENES) {
      await open(page, scene);
      for (const f of faults(width, scene, await read(page)))
        found.push(`${scene}: ${f}`);
      await page.unrouteAll({ behavior: "ignoreErrors" });
    }
    await context.close();
    expect(found).toEqual([]);
  });
}

test("Group Info lines up with the chat bar beside it and closes with X", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await signIn(page);
  await page.goto("/dashboard/messages/conv-atelier-fans");
  await page.getByRole("button", { name: "Group info" }).click();
  const info = page.getByTestId("group-info").locator("header");
  const chat = page
    .getByRole("region", { name: "Conversation", exact: true })
    .locator("header");
  const [a, b] = [(await info.boundingBox())!, (await chat.boundingBox())!];
  expect(Math.abs(a.y - b.y)).toBeLessThanOrEqual(1);
  expect(Math.abs(a.height - b.height)).toBeLessThanOrEqual(1);
  await expect(page.getByRole("button", { name: "Back to chat" })).toBeHidden();
  await page.getByRole("button", { name: "Close Group Info" }).click();
  await expect(page.getByTestId("group-info")).toHaveCount(0);
});

test("the check fails the inbox lifted into a centred phone column", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await signIn(page);
  await open(page, "bare");
  // as before 7 Dec: a 680 column in the middle, the title centred over it,
  // the state lifted 96 px for a tab bar that is not there
  await page.addStyleTag({
    content:
      "[data-messages-frame]{max-width:680px!important;margin:0 auto!important}[data-messages-bar] h1{text-align:center}[data-messages-state]{padding-bottom:96px!important}",
  });
  await page.waitForTimeout(200);
  const found = faults(1440, "bare", await read(page)).join("\n");
  expect(found).toContain("a column with bands");
  expect(found).toContain("off the centre of its area");
});
