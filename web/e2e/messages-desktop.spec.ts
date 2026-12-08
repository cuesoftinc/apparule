// Messages is designed for the screen it is on [7 Dec 2026]: "it's like you
// didn't take time to really design the platform for each screen size". The
// Messages frame (components/dashboard/messages/messages-frame.ts) is the
// edge-to-edge split variant of the page scaffold, as the Figma Web Messages
// master and Instagram's web inbox draw it. This fails when the frame is a
// column centred between empty bands, when the inbox is not 340 (400 from
// 1280) beside the open pane from 880, when 744 to 879 shows two panes, when
// the title is not left-aligned 16 px in on the scaffold's title line, when a
// chat bar is off that line, keeps its back arrow beside the inbox, loses it
// on a drill-in chat or is an empty strip, when an empty, error or no-access
// state is not centred in the space its pane leaves under its bars, when two
// states side by side are not on one line, when Group Info does not cover
// the chat with a back arrow under 1280 and sit beside it with an X from
// 1280, when the New Message modal closes with the phone's arrow from 744,
// and when the phone layout at 393 changes.
import { expect, test, type Page, type Route } from "@playwright/test";

const RAIL = 72;
const SPLIT = 880;
const WIDE = 1280;
const listWidth = (w: number) => (w >= WIDE ? 400 : 340);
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
const hang = () => undefined;

interface Box {
  left: number;
  right: number;
  top: number;
  bottom: number;
  width: number;
  height: number;
}

interface StateReading {
  area: Box;
  block: Box;
  /** The tops of the block's icon and title rows. */
  iconTop: number;
  titleTop: number;
  above: number;
  pane: "list" | "detail" | "frame";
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
  emptyBars: number;
  intro: { area: Box; content: Box; composerTop: number } | null;
  states: StateReading[];
  /** The top of the inbox's body (under its search and tabs) and of the
   *  "Your messages" prompt's state area beside it. */
  inboxBodyTop: number | null;
  promptTop: number | null;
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
    const seen = (el: Element) => box(el) !== null;
    const section =
      '[data-testid="chat-pane"] section[aria-label="Conversation"]';
    const chatHeaders = [...document.querySelectorAll(`${section} > header`)];
    const back = q(`${section} > header button[aria-label="Back"]`);
    // a bar a person can see that holds nothing: no words, no control, no
    // skeleton standing in for them
    const emptyBars = chatHeaders.filter(
      (h) =>
        seen(h) &&
        ((h as HTMLElement).innerText ?? "").trim() === "" &&
        ![...h.querySelectorAll("button, a, img, [data-skeleton]")].some(seen),
    ).length;
    const introEl = q('[data-testid="chat-intro"]');
    const composer = q(`${section} form`);
    let intro: Reading["intro"] = null;
    if (introEl && seen(introEl) && composer) {
      const kids = [...introEl.children].map((c) => c.getBoundingClientRect());
      const top = Math.min(...kids.map((k) => k.top));
      const bottom = Math.max(...kids.map((k) => k.bottom));
      const a = box(introEl)!;
      intro = {
        area: a,
        content: { ...a, top, bottom, height: bottom - top },
        composerTop: composer.getBoundingClientRect().top,
      };
    }
    const states = [...document.querySelectorAll("[data-messages-state]")]
      .map((el): StateReading | null => {
        const area = box(el);
        const block = box(el.firstElementChild);
        if (!area || !block) return null;
        const rows = el.firstElementChild!.children;
        const iconTop = rows[0]?.getBoundingClientRect().top ?? block.top;
        const titleTop = rows[1]?.getBoundingClientRect().top ?? block.top;
        // what sits above the state in its pane: its bar or toolbar
        const prev =
          el.previousElementSibling ??
          el.parentElement?.previousElementSibling ??
          null;
        const bottom = prev ? prev.getBoundingClientRect().bottom : 0;
        // a pane beside it (the inbox next to the prompt) is not above it
        const above = bottom <= area.top + 2 ? bottom : 0;
        const pane = el.closest("[data-messages-list]")
          ? "list"
          : el.closest("[data-messages-detail]")
            ? "detail"
            : "frame";
        return { area, block, iconTop, titleTop, above, pane };
      })
      .filter((s): s is StateReading => s !== null);
    const firstBar = chatHeaders.find(seen);
    const inboxBody = q("[data-messages-list] [data-inbox-body]");
    const prompt = q('[data-testid="no-chat-selected"] [data-messages-state]');
    return {
      inboxBodyTop:
        inboxBody && seen(inboxBody)
          ? inboxBody.getBoundingClientRect().top
          : null,
      promptTop:
        prompt && seen(prompt) ? prompt.getBoundingClientRect().top : null,
      main: box(q("main"))!,
      frame: box(q("[data-messages-frame]"))!,
      list: box(q("[data-messages-list]")),
      detail: box(q("[data-messages-detail]")),
      title: box(q("[data-messages-bar] h1")),
      bars: [...document.querySelectorAll("[data-messages-bar]")]
        .map((el) => box(el))
        .filter((b): b is Box => b !== null),
      chatBar: box(firstBar),
      backVisible: !!back && seen(back),
      emptyBars,
      intro,
      states,
    };
  });

type Scene =
  | "inbox"
  | "chat"
  | "chat-group"
  | "chat-error"
  | "chat-loading"
  | "chat-empty"
  | "chat-request"
  | "chat-locked"
  | "error"
  | "requests-empty"
  | "requests-error"
  | "search-none"
  | "bare";

const isChat = (s: Scene) => s.startsWith("chat");
/** Scenes whose state blocks are measured. */
const STATE_SCENES: Scene[] = [
  "chat-error",
  "error",
  "requests-empty",
  "requests-error",
  "search-none",
  "bare",
];

const near = (a: number, b: number, tol = 1) => Math.abs(a - b) <= tol;

function faults(width: number, scene: Scene, r: Reading): string[] {
  const out: string[] = [];
  if (!near(r.frame.left, r.main.left) || !near(r.frame.right, r.main.right))
    out.push(
      `the frame is ${Math.round(r.frame.width)} wide inside a ${Math.round(r.main.width)} main: a column with bands`,
    );
  if (!near(r.main.left, RAIL)) out.push(`main starts at ${r.main.left}`);
  const split = width >= SPLIT;
  const drillIn = isChat(scene) && !split;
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
  if (r.emptyBars > 0) out.push(`${r.emptyBars} empty bar(s) over the chat`);
  if (scene !== "bare") {
    if (isChat(scene)) {
      if (!r.detail) out.push("no chat pane");
      if (split && !r.list) out.push("the inbox is not beside the chat");
      if (!split && r.list) out.push("two panes under 880");
      // a failed chat beside the inbox has nothing for a bar to hold
      const wantsBar = !(scene === "chat-error" && split);
      if (r.chatBar) {
        if (!wantsBar) out.push("a bar over the failed chat beside the inbox");
        const barTop = r.bars[0]?.top ?? null;
        if (split && barTop !== null && !near(r.chatBar.top, barTop))
          out.push(
            `the chat bar starts at ${r.chatBar.top}, the inbox bar at ${barTop}`,
          );
        if (!near(r.chatBar.height, 56))
          out.push(`chat bar ${r.chatBar.height} tall`);
      } else if (wantsBar) out.push("no chat bar");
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
  if (scene === "chat-empty") {
    if (!r.intro) out.push("no Say hello intro");
    else {
      const gapTop = r.chatBar ? r.chatBar.bottom : r.frame.top;
      const want = (gapTop + r.intro.composerTop) / 2;
      const got = (r.intro.content.top + r.intro.content.bottom) / 2;
      if (!near(got, want, 2))
        out.push(
          `the intro sits ${Math.round(got - want)} y off the centre between the bar and the composer`,
        );
    }
  }
  // the prompt starts where the inbox's body starts, whatever the inbox
  // shows, so it never moves when only the inbox changed
  if (
    r.promptTop !== null &&
    r.inboxBodyTop !== null &&
    !near(r.promptTop, r.inboxBodyTop, 1)
  )
    out.push(
      `the prompt's area starts at ${Math.round(r.promptTop)}, the inbox body at ${Math.round(r.inboxBodyTop)}`,
    );
  if (!STATE_SCENES.includes(scene)) return out;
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
  // two states side by side (the inbox's and the pane's) share one line
  const inList = r.states.find((s) => s.pane === "list");
  const inDetail = r.states.find((s) => s.pane === "detail");
  if (inList && inDetail) {
    const a = (inList.block.top + inList.block.bottom) / 2;
    const b = (inDetail.block.top + inDetail.block.bottom) / 2;
    if (!near(a, b, 2))
      out.push(
        `the states side by side do not share one line: ${Math.round(a)} and ${Math.round(b)}`,
      );
    // their rows, not only their centres: the icons and the titles
    if (!near(inList.iconTop, inDetail.iconTop, 2))
      out.push(
        `the states side by side do not share one line: icons at ${Math.round(inList.iconTop)} and ${Math.round(inDetail.iconTop)}`,
      );
    if (!near(inList.titleTop, inDetail.titleTop, 2))
      out.push(
        `the states side by side do not share one line: titles at ${Math.round(inList.titleTop)} and ${Math.round(inDetail.titleTop)}`,
      );
  }
  if (scene === "bare") {
    const s = r.states[0];
    if (s && !near(s.area.width, r.frame.width, 1))
      out.push(`the bare state area is ${s.area.width} of ${r.frame.width}`);
  }
  return out;
}

const CHAT_URL: Partial<Record<Scene, string>> = {
  chat: "conv-nneka",
  "chat-group": "conv-atelier-fans",
  "chat-error": "conv-tunde",
  "chat-loading": "conv-tunde",
  "chat-empty": "conv-tunde",
  "chat-request": "conv-request-tolu",
  "chat-locked": "conv-lfw-crew",
};

async function open(page: Page, scene: Scene) {
  if (scene === "error")
    await page.route("**/api/mock/v1/inbox?folder=primary**", fail);
  if (scene === "bare") {
    await page.route("**/api/mock/v1/inbox?folder=primary**", none);
    await page.route("**/api/mock/v1/inbox?folder=requests**", none);
  }
  if (scene === "requests-empty")
    await page.route("**/api/mock/v1/inbox?folder=requests**", none);
  if (scene === "requests-error")
    await page.route("**/api/mock/v1/inbox?folder=requests**", fail);
  if (scene === "chat-error")
    await page.route("**/api/mock/v1/conversations/conv-tunde**", fail);
  if (scene === "chat-loading")
    await page.route("**/api/mock/v1/conversations/conv-tunde**", hang);
  if (scene === "chat-empty")
    await page.route(
      "**/api/mock/v1/conversations/conv-tunde/messages**",
      none,
    );
  if (scene === "chat-locked")
    await page.route(
      "**/api/mock/v1/conversations/conv-lfw-crew",
      async (route) => {
        const res = await route.fetch();
        route.fulfill({
          response: res,
          json: { ...(await res.json()), locked: true },
        });
      },
    );
  const chat = CHAT_URL[scene];
  await page.goto(chat ? `/dashboard/messages/${chat}` : "/dashboard/messages");
  const pane = page.getByTestId("chat-pane");
  if (scene === "chat" || scene === "chat-group" || scene === "chat-request")
    await expect(pane.getByRole("log")).toBeVisible();
  else if (scene === "chat-error")
    await expect(page.getByText("Couldn’t load this chat")).toBeVisible();
  else if (scene === "chat-loading")
    await expect(page.getByTestId("chat-skeleton")).toBeVisible();
  else if (scene === "chat-empty")
    await expect(page.getByTestId("chat-intro")).toBeVisible();
  else if (scene === "chat-locked")
    await expect(
      pane.getByPlaceholder("You’re no longer in this group"),
    ).toBeVisible();
  else if (scene === "bare")
    await expect(page.getByText("No messages yet")).toBeVisible();
  else if (scene === "error")
    await expect(page.getByText("Couldn’t load your inbox")).toBeVisible();
  else {
    await expect(
      page.getByTestId("inbox-pane").getByRole("link").first(),
    ).toBeVisible();
    if (scene === "requests-empty" || scene === "requests-error") {
      await page.getByRole("tab", { name: "Requests" }).click();
      await expect(
        page.getByText(
          scene === "requests-empty"
            ? "No requests"
            : "Couldn’t load your requests",
        ),
      ).toBeVisible();
    }
    if (scene === "search-none") {
      await page
        .getByRole("searchbox", { name: "Search messages" })
        .fill("zzqx");
      await expect(page.getByText("No conversations match")).toBeVisible();
    }
  }
  await page.waitForTimeout(400);
}

const SCENES: Scene[] = [
  "inbox",
  "chat",
  "chat-group",
  "chat-error",
  "chat-loading",
  "chat-empty",
  "chat-request",
  "chat-locked",
  "error",
  "requests-empty",
  "requests-error",
  "search-none",
  "bare",
];

async function widthPage(
  browser: import("@playwright/test").Browser,
  width: number,
  height?: number,
) {
  const touch = width < 1024;
  const context = await browser.newContext({
    viewport: { width, height: height ?? (touch ? 1133 : 900) },
    hasTouch: touch,
    isMobile: touch,
  });
  const page = await context.newPage();
  await signIn(page);
  return { context, page };
}

for (const width of WIDTHS) {
  test(`${width}: the Messages frame is designed for the width`, async ({
    browser,
  }) => {
    test.setTimeout(300_000);
    const { context, page } = await widthPage(browser, width);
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

// -- Group Info ---------------------------------------------------------------

interface InfoReading {
  chat: Box | null;
  panel: Box | null;
  panelBar: Box | null;
  chatBar: Box | null;
  inboxBar: Box | null;
  detail: Box | null;
  frame: Box;
  backVisible: boolean;
  closeVisible: boolean;
}

const readInfo = (page: Page) =>
  page.evaluate((): InfoReading => {
    const box = (el: Element | null | undefined) => {
      if (!el) return null;
      const r = el.getBoundingClientRect();
      if (r.width < 1 || r.height < 1) return null;
      const { left, right, top, bottom, width, height } = r;
      return { left, right, top, bottom, width, height };
    };
    const q = (s: string) => document.querySelector(s);
    return {
      chat: box(q('section[aria-label="Conversation"]')),
      panel: box(q('aside[aria-label="Group"]')),
      panelBar: box(q('section[aria-label="Group info"] > header')),
      chatBar: box(q('section[aria-label="Conversation"] > header')),
      inboxBar: box(q("[data-messages-bar]")),
      detail: box(q("[data-messages-detail]")),
      frame: box(q("[data-messages-frame]"))!,
      backVisible: !!box(q('button[aria-label="Back to chat"]')),
      closeVisible: !!box(q('button[aria-label="Close Group Info"]')),
    };
  });

function infoFaults(width: number, r: InfoReading): string[] {
  const out: string[] = [];
  if (!r.panel || !r.panelBar) return ["no Group Info panel"];
  if (!near(r.panelBar.height, 56))
    out.push(`panel bar ${r.panelBar.height} tall`);
  if (width >= WIDE) {
    if (!r.chat) out.push("the chat is hidden beside Group Info from 1280");
    if (!near(r.panel.width, 360))
      out.push(`the panel is ${r.panel.width} wide`);
    if (r.chatBar && !near(r.panelBar.top, r.chatBar.top))
      out.push(
        `the panel bar is ${r.panelBar.top - r.chatBar.top} off the chat bar`,
      );
    if (!r.closeVisible) out.push("no X beside the chat");
    if (r.backVisible) out.push("a back arrow beside the chat");
  } else {
    if (r.chat) out.push(`the chat shows beside Group Info at ${width}`);
    const pane = width >= SPLIT ? r.detail : r.frame;
    if (pane && !near(r.panel.width, pane.width))
      out.push(`the panel is ${r.panel.width} of the ${pane.width} it covers`);
    if (width >= SPLIT && r.inboxBar && !near(r.panelBar.top, r.inboxBar.top))
      out.push(
        `the panel bar is ${r.panelBar.top - r.inboxBar.top} off the inbox bar`,
      );
    if (!r.backVisible) out.push("no back arrow to the chat it covers");
    if (r.closeVisible)
      out.push(`an X at ${width}, where the panel covers the chat`);
  }
  return out;
}

async function openInfo(page: Page) {
  await page.goto("/dashboard/messages/conv-atelier-fans");
  await page.getByRole("button", { name: "Group info" }).click();
  await expect(page.getByTestId("group-info")).toBeVisible();
  await page.waitForTimeout(300);
}

for (const width of [1440, 1280, 1279, 1024, 834] as const) {
  test(`${width}: Group Info covers the chat under 1280 and sits beside it from 1280`, async ({
    browser,
  }) => {
    const { context, page } = await widthPage(browser, width);
    await openInfo(page);
    const found = infoFaults(width, await readInfo(page));
    const close = page.getByRole("button", {
      name: width >= WIDE ? "Close Group Info" : "Back to chat",
    });
    await close.click();
    await expect(page.getByTestId("group-info")).toHaveCount(0);
    await context.close();
    expect(found).toEqual([]);
  });
}

// -- New Message --------------------------------------------------------------

const readDialog = (page: Page) =>
  page.evaluate(() => {
    const d = document.querySelector('[data-testid="people-dialog"]');
    const seen = (s: string) => {
      const el = d?.querySelector(s);
      if (!el) return false;
      const r = el.getBoundingClientRect();
      return r.width > 0 && r.height > 0;
    };
    return {
      back: seen('header button[aria-label="Back"]'),
      close: seen('header button[aria-label="Close"]'),
    };
  });

function dialogFaults(
  width: number,
  step: "first" | "group",
  r: { back: boolean; close: boolean },
): string[] {
  const out: string[] = [];
  if (step === "group") {
    if (!r.back) out.push("New Group has no way back to New Message");
    return out;
  }
  if (width >= 744) {
    if (!r.close) out.push(`no X on the modal at ${width}`);
    if (r.back) out.push(`the phone's back arrow on the modal at ${width}`);
  } else {
    if (!r.back) out.push("the phone sheet lost its back arrow");
    if (r.close) out.push("an X on the phone sheet");
  }
  return out;
}

for (const width of [1440, 1024, 744, 393] as const) {
  test(`${width}: New Message closes as a modal from 744 and as the phone sheet under it`, async ({
    browser,
  }) => {
    const { context, page } = await widthPage(
      browser,
      width,
      width < 744 ? 852 : undefined,
    );
    await page.goto("/dashboard/messages");
    await page
      .getByRole("button", { name: "New message", exact: true })
      .click();
    const dialog = page.getByTestId("people-dialog");
    await expect(dialog).toBeVisible();
    const found = dialogFaults(width, "first", await readDialog(page));
    await dialog.getByRole("button", { name: /Create a Group/ }).click();
    await expect(dialog).toHaveAttribute("data-mode", "group");
    found.push(...dialogFaults(width, "group", await readDialog(page)));
    await dialog.getByRole("button", { name: "Back" }).click();
    await expect(dialog).toHaveAttribute("data-mode", "message");
    await dialog
      .getByRole("button", { name: width >= 744 ? "Close" : "Back" })
      .click();
    await expect(dialog).toHaveCount(0);
    await context.close();
    expect(found).toEqual([]);
  });
}

// -- the phone at 393 ---------------------------------------------------------

interface PhoneReading {
  vw: number;
  vh: number;
  railVisible: boolean;
  tabs: Box | null;
  title: Box | null;
  titleSize: string;
  list: Box | null;
  detail: Box | null;
  search: Box | null;
  back: boolean;
  chatBar: Box | null;
  composer: Box | null;
  state: { area: Box; block: Box } | null;
}

const readPhone = (page: Page) =>
  page.evaluate((): PhoneReading => {
    const box = (el: Element | null | undefined) => {
      if (!el) return null;
      const r = el.getBoundingClientRect();
      if (r.width < 1 || r.height < 1) return null;
      const { left, right, top, bottom, width, height } = r;
      return { left, right, top, bottom, width, height };
    };
    const q = (s: string) => document.querySelector(s);
    const h1 = q("[data-messages-bar] h1");
    const stateEl = [
      ...document.querySelectorAll("[data-messages-state]"),
    ].find((el) => box(el));
    return {
      vw: window.innerWidth,
      vh: window.innerHeight,
      railVisible: !!box(q('[data-testid="nav-rail-slot"]')),
      tabs: box(q('nav[aria-label="Tabs"]')),
      title: box(h1),
      titleSize: h1 ? getComputedStyle(h1).fontSize : "",
      list: box(q("[data-messages-list]")),
      detail: box(q("[data-messages-detail]")),
      search: box(
        q('[data-testid="inbox-pane"] input[type="search"]')?.parentElement,
      ),
      back: !!box(
        q(
          'section[aria-label="Conversation"] > header button[aria-label="Back"]',
        ),
      ),
      chatBar: box(q('section[aria-label="Conversation"] > header')),
      composer: box(q('section[aria-label="Conversation"] form')),
      state: stateEl
        ? { area: box(stateEl)!, block: box(stateEl.firstElementChild)! }
        : null,
    };
  });

function phoneFaults(
  scene: "inbox" | "chat" | "error",
  r: PhoneReading,
): string[] {
  const out: string[] = [];
  if (r.railVisible) out.push("a rail on the phone");
  if (scene === "chat") {
    if (r.list) out.push("the inbox beside the chat on the phone");
    if (r.tabs) out.push("the tab bar over the chat");
    if (!r.back) out.push("no back arrow on the phone chat");
    if (!r.chatBar || !near(r.chatBar.height, 56))
      out.push("the chat bar is not 56");
    if (!r.composer) out.push("no composer");
    return out;
  }
  if (!r.tabs) out.push("no tab bar on the phone inbox");
  if (r.detail) out.push("a second pane on the phone");
  if (!r.title) out.push("no Messages title");
  else {
    const cx = (r.title.left + r.title.right) / 2;
    if (!near(cx, r.vw / 2, 1.5))
      out.push(`the phone title is ${Math.round(cx - r.vw / 2)} off centre`);
    if (r.titleSize !== "17px") out.push(`the phone title is ${r.titleSize}`);
  }
  if (!r.list || !near(r.list.width, r.vw))
    out.push("the inbox is not the full width");
  if (
    r.search &&
    (!near(r.search.left, 16) || !near(r.search.right, r.vw - 16))
  )
    out.push(`the search runs ${r.search.left} to ${r.search.right}`);
  if (scene === "error") {
    // the scaffold's phone rule: the page stops 96 px above the screen foot,
    // clear of the floating tab bar, and the state is centred in what is left
    if (!r.state) out.push("no state");
    else {
      const { area, block } = r.state;
      const got = (block.top + block.bottom) / 2;
      const want = (area.top + area.bottom) / 2;
      if (!near(got, want, 2))
        out.push(
          `the phone state is ${Math.round(got - want)} off the centre of its area`,
        );
      if (!near(area.bottom, r.vh - 96))
        out.push(
          `the phone state area ends ${Math.round(r.vh - area.bottom)} above the foot, not 96`,
        );
      if (r.tabs && area.bottom > r.tabs.top + 1)
        out.push("the phone state area runs under the tab bar");
    }
  }
  return out;
}

test("393: the phone keeps its one-pane layout", async ({ browser }) => {
  const context = await browser.newContext({
    viewport: { width: 393, height: 852 },
    hasTouch: true,
    isMobile: true,
  });
  const page = await context.newPage();
  await signIn(page);
  const found: string[] = [];
  await page.goto("/dashboard/messages");
  await expect(
    page.getByTestId("inbox-pane").getByRole("link").first(),
  ).toBeVisible();
  found.push(
    ...phoneFaults("inbox", await readPhone(page)).map((f) => `inbox: ${f}`),
  );
  await page.route("**/api/mock/v1/inbox?folder=primary**", fail);
  await page.goto("/dashboard/messages");
  await expect(page.getByText("Couldn’t load your inbox")).toBeVisible();
  found.push(
    ...phoneFaults("error", await readPhone(page)).map((f) => `error: ${f}`),
  );
  await page.unrouteAll({ behavior: "ignoreErrors" });
  await page.goto("/dashboard/messages/conv-nneka");
  await expect(page.getByTestId("chat-pane").getByRole("log")).toBeVisible();
  found.push(
    ...phoneFaults("chat", await readPhone(page)).map((f) => `chat: ${f}`),
  );
  await context.close();
  expect(found).toEqual([]);
});

// -- the checks fail what they guard -----------------------------------------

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

test("the check fails an empty bar over a failed chat and a lost back arrow", async ({
  browser,
}) => {
  const { context, page } = await widthPage(browser, 1024);
  await open(page, "chat-error");
  await page.addStyleTag({
    content:
      'section[aria-label="Conversation"] > header{display:flex!important}section[aria-label="Conversation"] > header button{display:none!important}',
  });
  await page.waitForTimeout(200);
  const wide = faults(1024, "chat-error", await read(page)).join("\n");
  expect(wide).toContain("empty bar");
  expect(wide).toContain("a bar over the failed chat");
  await context.close();
  const phone = await widthPage(browser, 834);
  await open(phone.page, "chat-loading");
  await phone.page.addStyleTag({
    content:
      'section[aria-label="Conversation"] > header button[aria-label="Back"]{display:none!important}',
  });
  await phone.page.waitForTimeout(200);
  expect(
    faults(834, "chat-loading", await read(phone.page)).join("\n"),
  ).toContain("no back arrow on the drill-in chat");
  await phone.context.close();
});

test("the check fails two states side by side on different lines", async ({
  browser,
}) => {
  const { context, page } = await widthPage(browser, 1280);
  await open(page, "requests-empty");
  await page.addStyleTag({
    content: '[data-testid="no-chat-selected"]{padding-top:0!important}',
  });
  await page.waitForTimeout(200);
  expect(faults(1280, "requests-empty", await read(page)).join("\n")).toContain(
    "do not share one line",
  );
  await context.close();
});

test("the check fails side-by-side states whose rows differ though their centres match", async ({
  browser,
}) => {
  const { context, page } = await widthPage(browser, 1280);
  await open(page, "requests-empty");
  // as before 8 Dec: each block only as tall as its copy, centred
  await page.addStyleTag({
    content:
      "[data-messages-block]{min-height:0!important;justify-content:center!important}",
  });
  await page.waitForTimeout(200);
  expect(faults(1280, "requests-empty", await read(page)).join("\n")).toContain(
    "icons at",
  );
  await context.close();
});

test("the check fails a prompt that moves with the inbox", async ({
  browser,
}) => {
  const { context, page } = await widthPage(browser, 1280);
  await open(page, "inbox");
  await page.addStyleTag({
    content: '[data-testid="no-chat-selected"]{padding-top:0!important}',
  });
  await page.waitForTimeout(200);
  expect(faults(1280, "inbox", await read(page)).join("\n")).toContain(
    "the prompt's area starts",
  );
  await context.close();
});

test("the check fails Group Info with the wide X under 1280, and the phone arrow on the modal", async ({
  browser,
}) => {
  const { context, page } = await widthPage(browser, 1279);
  await openInfo(page);
  await page.addStyleTag({
    content:
      'button[aria-label="Close Group Info"]{display:grid!important}button[aria-label="Back to chat"]{display:none!important}',
  });
  await page.waitForTimeout(200);
  const info = infoFaults(1279, await readInfo(page)).join("\n");
  expect(info).toContain("an X at 1279");
  expect(info).toContain("no back arrow to the chat it covers");
  await page.goto("/dashboard/messages");
  await page.getByRole("button", { name: "New message", exact: true }).click();
  await expect(page.getByTestId("people-dialog")).toBeVisible();
  await page.addStyleTag({
    content:
      '[data-testid="people-dialog"] header button[aria-label="Back"]{display:grid!important}[data-testid="people-dialog"] header button[aria-label="Close"]{display:none!important}',
  });
  await page.waitForTimeout(200);
  const modal = dialogFaults(1279, "first", await readDialog(page)).join("\n");
  expect(modal).toContain("no X on the modal");
  expect(modal).toContain("the phone's back arrow on the modal");
  await context.close();
});

test("the check fails a phone title pushed off centre", async ({ browser }) => {
  const context = await browser.newContext({
    viewport: { width: 393, height: 852 },
    hasTouch: true,
    isMobile: true,
  });
  const page = await context.newPage();
  await signIn(page);
  await page.goto("/dashboard/messages");
  await expect(
    page.getByTestId("inbox-pane").getByRole("link").first(),
  ).toBeVisible();
  await page.addStyleTag({
    content: "[data-messages-bar] > span:first-child{display:none!important}",
  });
  await page.waitForTimeout(200);
  expect(phoneFaults("inbox", await readPhone(page)).join("\n")).toContain(
    "off centre",
  );
  await context.close();
});
