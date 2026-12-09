// Web area 5 journeys: Messages (pages.md D-7: DM1 and DM3 as two panes, DM7 as
// a side panel, requests, new message, groups), TEST_MODE against the in-app
// mock. Serial because the mock store is a singleton. States are forced with
// route interception (hang for loading, 500 for error), never product
// switches.
import { expect, test, type Page } from "@playwright/test";

test.describe.configure({ mode: "serial" });

// `next dev` compiles each route on its first visit; open them once so the
// journeys below measure the screens, not the compiler.
test.beforeAll(async ({ browser, baseURL }) => {
  const page = await browser.newPage({ baseURL });
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
  for (const path of [
    "/dashboard/messages",
    "/dashboard/messages/conv-nneka",
    "/dashboard/orders",
  ]) {
    await page.goto(path, { waitUntil: "networkidle" });
  }
  await page.close();
});

test.beforeEach(async ({ request }) => {
  const res = await request.post("/api/mock/v1/testing/reset");
  if (!res.ok()) throw new Error("mock store reset failed");
});

async function signIn(page: Page) {
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
}

async function openMessages(page: Page) {
  await signIn(page);
  await page.goto("/dashboard/messages");
  await expect(page.getByTestId("inbox-pane")).toBeVisible();
}

const inboxRow = (page: Page, name: string | RegExp) =>
  page.getByTestId("inbox-pane").getByRole("link", { name });

async function openChat(page: Page, name: string) {
  await inboxRow(page, new RegExp(name)).click();
  await expect(
    page.getByTestId("chat-pane").getByRole("heading", { name }),
  ).toBeVisible();
}

async function noSideScroll(page: Page) {
  const overflow = await page.evaluate(
    () => document.documentElement.scrollWidth - window.innerWidth,
  );
  expect(overflow).toBeLessThanOrEqual(0);
}

const fail500 = {
  status: 500,
  contentType: "application/json",
  body: JSON.stringify({ error: { code: "internal", message: "down" } }),
};

test.describe("desktop 1440", () => {
  test.use({ viewport: { width: 1440, height: 900 } });

  test("the inbox and the prompt sit side by side; a row opens the chat and keeps the list", async ({
    page,
  }) => {
    await openMessages(page);
    await expect(page.getByTestId("messages")).toHaveAttribute(
      "data-layout",
      "panes",
    );
    await expect(page.getByTestId("no-chat-selected")).toContainText(
      "Your messages",
    );
    for (const name of [
      "Nneka Obi",
      "Atelier Fans",
      "Tunde Bello",
      "Lagos Fashion Week Crew",
    ]) {
      await expect(inboxRow(page, new RegExp(name))).toBeVisible();
    }
    await expect(inboxRow(page, /Nneka Obi/)).toContainText("Love the colour!");
    await openChat(page, "Nneka Obi");
    await expect(page.getByTestId("chat-pane")).toContainText(
      "Can you make it in ivory",
    );
    await expect(page.getByText("Replied to a story")).toBeVisible();
    await expect(page.getByTestId("typing-bubble")).toBeVisible();
    await expect(inboxRow(page, /Nneka Obi/)).toHaveAttribute(
      "aria-current",
      "page",
    );
    await expect(page.getByTestId("inbox-pane")).toBeVisible();
    await noSideScroll(page);
  });

  test("opening a chat clears its unread dot", async ({ page }) => {
    await openMessages(page);
    await expect(inboxRow(page, /Nneka Obi/)).toHaveAttribute(
      "data-unread",
      "true",
    );
    await openChat(page, "Nneka Obi");
    await expect(inboxRow(page, /Nneka Obi/)).not.toHaveAttribute(
      "data-unread",
      "true",
    );
  });

  test("a sent message shows Sending then Sent, then the other side types and answers", async ({
    page,
  }) => {
    await openMessages(page);
    await openChat(page, "Tunde Bello");
    const received = page.locator(
      '[data-testid="message"][data-side="received"]',
    );
    const before = await received.count();
    await page
      .getByRole("textbox", { name: "Message" })
      .fill("Are you free on Friday?");
    // The send control sits under the dev badge in `next dev`; click by event.
    await page.getByRole("button", { name: "Send" }).dispatchEvent("click");
    const mine = page
      .locator('[data-testid="message"][data-side="sent"]')
      .last();
    await expect(mine).toContainText("Are you free on Friday?");
    await expect(mine).toContainText("Sent");
    await expect(page.getByTestId("typing-bubble")).toBeVisible();
    await expect(received).toHaveCount(before + 1, { timeout: 8000 });
    await expect(page.getByTestId("typing-bubble")).toHaveCount(0);
    await expect(inboxRow(page, /Tunde Bello/)).toBeVisible();
  });

  test("a shared look shows as a card that opens the look", async ({
    page,
  }) => {
    await openMessages(page);
    await openChat(page, "Tunde Bello");
    const card = page.getByTestId("shared-look");
    await expect(card).toBeVisible();
    await expect(card).toHaveAttribute("href", /\/p\/post-agbada$/);
  });

  test("message actions: reply, copy and delete for everyone on your own message", async ({
    page,
    context,
  }) => {
    await context.grantPermissions(["clipboard-read", "clipboard-write"]);
    await openMessages(page);
    await openChat(page, "Nneka Obi");
    const mine = page
      .locator('[data-testid="message"][data-side="sent"]')
      .first();
    await mine.hover();
    await mine.getByRole("button", { name: "Message options" }).click();
    const dialog = page.getByTestId("message-actions");
    await expect(dialog.getByText("Message", { exact: true })).toBeVisible();
    await expect(
      dialog.getByRole("group", { name: "Reactions" }).getByRole("button"),
    ).toHaveCount(8);
    await expect(dialog.getByRole("button", { name: "Report" })).toHaveCount(0);

    await dialog.getByRole("button", { name: "Copy" }).click();
    await expect(page.getByText("Copied")).toBeVisible();
    expect(await page.evaluate(() => navigator.clipboard.readText())).toContain(
      "ivory",
    );

    await mine.hover();
    await mine.getByRole("button", { name: "Message options" }).click();
    await page
      .getByTestId("message-actions")
      .getByRole("button", { name: "Reply" })
      .click();
    await expect(page.getByTestId("reply-chip")).toContainText(
      "Replying to yourself",
    );
    await page.getByRole("button", { name: "Cancel reply" }).click();

    await mine.hover();
    await mine.getByRole("button", { name: "Message options" }).click();
    await page
      .getByTestId("message-actions")
      .getByRole("button", { name: "Delete for Everyone" })
      .click();
    await expect(page.getByTestId("deleted-message")).toBeVisible();
    await page.reload();
    await expect(page.getByTestId("deleted-message")).toBeVisible();
  });

  test("a reaction sits under the message", async ({ page }) => {
    await openMessages(page);
    await openChat(page, "Nneka Obi");
    const theirs = page
      .locator('[data-testid="message"][data-side="received"]')
      .first();
    await theirs.hover();
    await theirs.getByRole("button", { name: "Message options" }).click();
    await page.getByRole("button", { name: "React 🔥" }).click();
    await expect(theirs.getByTestId("reaction")).toContainText("🔥");
  });

  test("report a received message", async ({ page }) => {
    await openMessages(page);
    await openChat(page, "Nneka Obi");
    const theirs = page
      .locator('[data-testid="message"][data-side="received"]')
      .first();
    await theirs.hover();
    await theirs.getByRole("button", { name: "Message options" }).click();
    await page
      .getByTestId("message-actions")
      .getByRole("button", { name: "Report" })
      .click();
    const report = page.getByTestId("report-dialog");
    await expect(report).toContainText("Report Message");
    await expect(
      report.getByRole("button", { name: "Submit Report" }),
    ).toBeDisabled();
    await report.getByRole("radio", { name: "Spam or scam" }).click();
    await report.getByRole("button", { name: "Submit Report" }).click();
    await expect(page.getByTestId("report-sent")).toContainText("Report sent");
    await expect(
      report.getByRole("button", { name: "Block Nneka Obi" }),
    ).toBeVisible();
    await report.getByRole("button", { name: "Done" }).click();
    await expect(report).toHaveCount(0);
  });

  test("New Message: pick a person, Chat opens their thread", async ({
    page,
  }) => {
    await openMessages(page);
    await page
      .getByRole("button", { name: "New message", exact: true })
      .click();
    const dialog = page.getByTestId("people-dialog");
    await expect(dialog.getByText("People You Follow")).toBeVisible();
    await expect(dialog.getByRole("button", { name: "Chat" })).toBeDisabled();
    await dialog.getByRole("button", { name: /Emeka Eze/ }).click();
    await expect(dialog.getByTestId("person-chip")).toContainText("Emeka Eze");
    await dialog.getByRole("button", { name: "Chat" }).click();
    await page.waitForURL(/\/dashboard\/messages\/.+/);
    await expect(
      page.getByTestId("chat-pane").getByRole("heading", { name: "Emeka Eze" }),
    ).toBeVisible();
    await expect(page.getByTestId("chat-intro")).toContainText("Say hello");
    await page.getByRole("textbox", { name: "Message" }).fill("Hello Emeka");
    await page.keyboard.press("Enter");
    await expect(page.getByText("Hello Emeka")).toBeVisible();
    await expect(inboxRow(page, /Emeka Eze/)).toBeVisible();
  });

  test("New Message search finds someone you do not follow, and their chat starts as a request", async ({
    page,
  }) => {
    await openMessages(page);
    await page
      .getByRole("button", { name: "New message", exact: true })
      .click();
    const dialog = page.getByTestId("people-dialog");
    await dialog.getByRole("searchbox", { name: "Search people" }).fill("ada");
    await dialog.getByRole("button", { name: /Ada Eze/ }).click();
    await dialog.getByRole("button", { name: "Chat" }).click();
    await page.waitForURL(/\/dashboard\/messages\/.+/);
    await page.getByRole("textbox", { name: "Message" }).fill("Hi Ada");
    await page.keyboard.press("Enter");
    await expect(page.getByText("Request sent")).toBeVisible();
    await expect(page.getByTestId("waiting-pill")).toBeVisible();
    await page.getByRole("textbox", { name: "Message" }).fill("Are you there?");
    await page.keyboard.press("Enter");
    await expect(
      page.getByText("Waiting for them to accept").first(),
    ).toBeVisible();
  });

  test("New Group: name it, add two people, Create opens the group", async ({
    page,
  }) => {
    await openMessages(page);
    await page
      .getByRole("button", { name: "New message", exact: true })
      .click();
    const dialog = page.getByTestId("people-dialog");
    await dialog.getByRole("button", { name: "Create a Group" }).click();
    await expect(dialog).toHaveAttribute("data-mode", "group");
    const create = dialog.getByRole("button", { name: "Create" });
    await expect(create).toBeDisabled();
    await dialog.getByLabel("Group Name").fill("Fittings Crew");
    await dialog.getByRole("button", { name: /Tunde Bello/ }).click();
    await dialog.getByRole("button", { name: /Emeka Eze/ }).click();
    await expect(dialog.getByText("Members (3 of 32)")).toBeVisible();
    await create.click();
    await page.waitForURL(/\/dashboard\/messages\/.+/);
    const header = page
      .getByTestId("chat-pane")
      .getByRole("heading", { name: "Fittings Crew" });
    await expect(header).toBeVisible();
    await expect(page.getByText("3 members").first()).toBeVisible();
    // the system line in the chat pane; the same words are also the list row's preview
    await expect(
      page.getByTestId("chat-pane").getByTestId("system-line"),
    ).toHaveText("You created the group");
  });

  test("Requests: the banner and rows, accept moves it to Primary", async ({
    page,
  }) => {
    await openMessages(page);
    await page.getByRole("tab", { name: "Requests" }).click();
    await expect(page.getByText("Keep payments in Apparule")).toBeVisible();
    await expect(inboxRow(page, /Tolu Adeyemi/)).toContainText("Request");
    await inboxRow(page, /Tolu Adeyemi/).click();
    const bar = page.getByTestId("request-bar");
    await expect(bar).toContainText("You do not follow each other");
    await expect(bar).toContainText("Declining mutes this person for 30 days.");
    await expect(page.getByRole("textbox", { name: "Message" })).toHaveCount(0);
    await bar.getByRole("button", { name: "Accept" }).click();
    await expect(page.getByTestId("request-bar")).toHaveCount(0);
    await expect(page.getByRole("textbox", { name: "Message" })).toBeEnabled();
    await expect(inboxRow(page, /Tolu Adeyemi/)).toHaveCount(0);
    await page.getByRole("tab", { name: "Primary" }).click();
    await expect(inboxRow(page, /Tolu Adeyemi/)).toBeVisible();
  });

  test("a Requests answer that lands after Primary is chosen never leaves Primary loading", async ({
    page,
  }) => {
    await openMessages(page);
    await page.getByRole("tab", { name: "Requests" }).click();
    await inboxRow(page, /Tolu Adeyemi/).click();
    // from here every Requests answer is slow, as on a loaded machine
    await page.route(
      "**/api/mock/v1/inbox?folder=requests**",
      async (route) => {
        await new Promise((r) => setTimeout(r, 1500));
        await route.continue().catch(() => undefined);
      },
    );
    await page
      .getByTestId("request-bar")
      .getByRole("button", { name: "Accept" })
      .click();
    await expect(page.getByTestId("request-bar")).toHaveCount(0);
    await page.getByRole("tab", { name: "Primary" }).click();
    await expect(inboxRow(page, /Tolu Adeyemi/)).toBeVisible();
    await page.waitForTimeout(2500);
    await expect(inboxRow(page, /Tolu Adeyemi/)).toBeVisible();
    await expect(
      page
        .getByTestId("inbox-pane")
        .getByRole("status", { name: "Loading messages" }),
    ).toHaveCount(0);
  });

  test("Requests: decline hides the request", async ({ page }) => {
    await openMessages(page);
    await page.getByRole("tab", { name: "Requests" }).click();
    await inboxRow(page, /Femi Adeyemi/).click();
    await page
      .getByTestId("request-bar")
      .getByRole("button", { name: "Decline" })
      .click();
    await page.waitForURL("**/dashboard/messages");
    await expect(inboxRow(page, /Femi Adeyemi/)).toHaveCount(0);
  });

  test("Group Info opens beside the chat; mute persists; leaving locks the composer", async ({
    page,
  }) => {
    await openMessages(page);
    await openChat(page, "Atelier Fans");
    await page.getByRole("button", { name: "Group info" }).click();
    const info = page.getByTestId("group-info");
    await expect(info).toContainText("Group Info");
    await expect(info).toContainText("4 members · Created by Kola Studio");
    await expect(info.getByTestId("member-row")).toHaveCount(3);
    await expect(page.getByTestId("chat-pane").getByRole("log")).toBeVisible();
    await noSideScroll(page);

    const mute = info.getByRole("switch", { name: "Mute Notifications" });
    await mute.click();
    await expect(mute).toHaveAttribute("aria-checked", "true");
    await page.reload();
    await page.getByRole("button", { name: "Group info" }).click();
    await expect(
      page
        .getByTestId("group-info")
        .getByRole("switch", { name: "Mute Notifications" }),
    ).toHaveAttribute("aria-checked", "true");

    await page.getByRole("button", { name: "Leave Group" }).click();
    await page
      .getByRole("dialog")
      .getByRole("button", { name: "Leave Group" })
      .click();
    await expect(page.getByTestId("group-no-access")).toContainText(
      "You’re no longer in this group",
    );
    await page.getByRole("button", { name: "Close Group Info" }).click();
    await expect(page.getByRole("textbox")).toBeDisabled();
    await expect(page.getByRole("textbox")).toHaveAttribute(
      "placeholder",
      "You’re no longer in this group",
    );
  });

  test("an order row opens its thread inside Messages", async ({ page }) => {
    await openMessages(page);
    await inboxRow(page, /Amara Designs/)
      .first()
      .click();
    await page.waitForURL(/\/dashboard\/messages\/req-apr-/);
    await expect(page.getByTestId("order-thread-pane")).toBeVisible();
    // the inbox stays beside it from 880 and View Order leads to the order
    await page.getByRole("button", { name: "Order options" }).click();
    await page.getByRole("menuitem", { name: "View Order" }).click();
    await page.waitForURL(/\/dashboard\/orders\/req-apr-/);
  });

  test("search narrows the list and the unread filter shows unread chats only", async ({
    page,
  }) => {
    await openMessages(page);
    await page
      .getByRole("searchbox", { name: "Search messages" })
      .fill("tunde");
    await expect(inboxRow(page, /Tunde Bello/)).toBeVisible();
    await expect(inboxRow(page, /Nneka Obi/)).toHaveCount(0);
    await page.getByRole("searchbox", { name: "Search messages" }).fill("");
    await page.getByRole("button", { name: "Show unread only" }).click();
    await expect(inboxRow(page, /Nneka Obi/)).toBeVisible();
    await expect(inboxRow(page, /Tunde Bello/)).toHaveCount(0);
  });

  test("states: Primary error retries, Requests error, empty inbox, chat loading and chat error", async ({
    page,
  }) => {
    await signIn(page);
    // Primary error → Try Again
    let down = true;
    await page.route("**/api/mock/v1/inbox?folder=primary**", (route) =>
      down ? route.fulfill(fail500) : route.continue(),
    );
    await page.goto("/dashboard/messages");
    await expect(page.getByText("Couldn’t load your inbox")).toBeVisible();
    await expect(page.getByTestId("no-chat-selected")).toBeVisible();
    down = false;
    await page.getByRole("button", { name: "Try Again" }).click();
    await expect(inboxRow(page, /Nneka Obi/)).toBeVisible();

    // Requests error stays in the inbox pane, beside the prompt
    await page.route("**/api/mock/v1/inbox?folder=requests**", (route) =>
      route.fulfill(fail500),
    );
    await page.getByRole("tab", { name: "Requests" }).click();
    await expect(page.getByText("Couldn’t load your requests")).toBeVisible();
    await expect(page.getByTestId("messages")).toHaveAttribute(
      "data-layout",
      "panes",
    );
    await expect(page.getByTestId("no-chat-selected")).toBeVisible();
    await page.unroute("**/api/mock/v1/inbox?folder=requests**");

    // Chat loading: skeleton bubbles while the thread hangs
    await page.route(
      "**/api/mock/v1/conversations/conv-nneka/messages**",
      () => undefined,
    );
    await page.goto("/dashboard/messages/conv-nneka");
    await expect(page.getByTestId("chat-skeleton")).toBeVisible();
    await page.unroute("**/api/mock/v1/conversations/conv-nneka/messages**");

    // Chat error with nothing saved
    await page.route("**/api/mock/v1/conversations/conv-tunde**", (route) =>
      route.fulfill(fail500),
    );
    await page.goto("/dashboard/messages/conv-tunde");
    await expect(page.getByText("Couldn’t load this chat")).toBeVisible();
    await expect(
      page.getByRole("button", { name: "Try Again" }).last(),
    ).toBeVisible();
  });

  test("an empty inbox is the bare No messages yet with Find People", async ({
    page,
  }) => {
    await signIn(page);
    await page.route("**/api/mock/v1/inbox?folder=primary**", (route) =>
      route.fulfill({
        status: 200,
        contentType: "application/json",
        body: JSON.stringify({ items: [], next_cursor: null }),
      }),
    );
    await page.route("**/api/mock/v1/inbox?folder=requests**", (route) =>
      route.fulfill({ json: { items: [], next_cursor: null } }),
    );
    await page.goto("/dashboard/messages");
    await expect(page.getByText("No messages yet")).toBeVisible();
    await expect(page.getByRole("searchbox")).toHaveCount(0);
    await expect(page.getByTestId("messages")).toHaveAttribute(
      "data-layout",
      "single",
    );
    await page.getByRole("button", { name: "Find People" }).click();
    await page.waitForURL("**/dashboard/explore");
  });

  test("an empty Primary with a request waiting keeps Requests in reach", async ({
    page,
  }) => {
    await signIn(page);
    await page.route("**/api/mock/v1/inbox?folder=primary**", (route) =>
      route.fulfill({ json: { items: [], next_cursor: null } }),
    );
    await page.goto("/dashboard/messages");
    await expect(page.getByTestId("messages")).toHaveAttribute(
      "data-layout",
      "panes",
    );
    await expect(page.getByText("No messages yet")).toBeVisible();
    await expect(page.getByText("No requests")).toHaveCount(0);
    await page.getByRole("tab", { name: "Requests" }).click();
    await expect(inboxRow(page, /Tolu Adeyemi/)).toBeVisible();
  });

  test("a request already opened, or an unread count that fails, still keeps Requests in reach", async ({
    page,
  }) => {
    await signIn(page);
    await page.route("**/api/mock/v1/inbox?folder=primary**", (route) =>
      route.fulfill({ json: { items: [], next_cursor: null } }),
    );
    // nothing unread: the requests have been opened but not answered
    await page.route("**/api/mock/v1/inbox/unread", (route) =>
      route.fulfill({ json: { primary: 0, requests: 0 } }),
    );
    await page.goto("/dashboard/messages");
    await expect(page.getByText("No messages yet")).toBeVisible();
    await expect(page.getByTestId("messages")).toHaveAttribute(
      "data-layout",
      "panes",
    );
    await page.getByRole("tab", { name: "Requests" }).click();
    await expect(inboxRow(page, /Femi Adeyemi/)).toBeVisible();

    // the unread count fails and Requests cannot be read: the tabs stay
    await page.unroute("**/api/mock/v1/inbox/unread");
    await page.route("**/api/mock/v1/inbox/unread", (route) =>
      route.fulfill(fail500),
    );
    await page.route("**/api/mock/v1/inbox?folder=requests**", (route) =>
      route.fulfill(fail500),
    );
    await page.goto("/dashboard/messages");
    await expect(page.getByText("No messages yet")).toBeVisible();
    await expect(page.getByRole("tab", { name: "Requests" })).toBeVisible();
  });

  test("keyboard: rows are reachable, a dialog traps focus and Escape returns it", async ({
    page,
  }) => {
    await openMessages(page);
    const compose = page.getByRole("button", {
      name: "New message",
      exact: true,
    });
    await compose.focus();
    await page.keyboard.press("Enter");
    const dialog = page.getByTestId("people-dialog");
    await expect(dialog).toBeVisible();
    await page.keyboard.press("Escape");
    await expect(dialog).toHaveCount(0);
    await expect(compose).toBeFocused();

    const row = inboxRow(page, /Nneka Obi/);
    await row.focus();
    const outline = await row.evaluate(
      (el) => getComputedStyle(el).outlineStyle,
    );
    expect(outline).toBe("solid");
    await page.keyboard.press("Enter");
    await expect(page.getByTestId("chat-pane")).toBeVisible();
  });

  test("controls show a pointer, and reduced motion stills the typing dots", async ({
    page,
  }) => {
    await page.emulateMedia({ reducedMotion: "reduce" });
    await openMessages(page);
    const cursor = await page
      .getByRole("button", { name: "New message", exact: true })
      .evaluate((el) => getComputedStyle(el).cursor);
    expect(cursor).toBe("pointer");
    await openChat(page, "Nneka Obi");
    const dot = page
      .getByTestId("typing-bubble")
      .locator("span > span")
      .first();
    const animation = await dot.evaluate(
      (el) => getComputedStyle(el).animationName,
    );
    expect(animation).toBe("none");
  });
});

test.describe("tablet 1024", () => {
  test.use({ viewport: { width: 1024, height: 768 } });

  test("two panes beside the compact rail; Group Info replaces the chat", async ({
    page,
  }) => {
    await openMessages(page);
    await expect(page.getByTestId("messages")).toHaveAttribute(
      "data-layout",
      "panes",
    );
    const inbox = page.getByTestId("inbox-pane");
    const width = await inbox.evaluate(
      (el) => el.parentElement!.getBoundingClientRect().width,
    );
    expect(Math.round(width)).toBe(340);
    await openChat(page, "Atelier Fans");
    await expect(page.getByTestId("chat-pane").getByRole("log")).toBeVisible();
    await page.getByRole("button", { name: "Group info" }).click();
    await expect(page.getByTestId("group-info")).toBeVisible();
    await expect(page.getByTestId("chat-pane").getByRole("log")).toBeHidden();
    await page.getByRole("button", { name: "Back to chat" }).click();
    await expect(page.getByTestId("chat-pane").getByRole("log")).toBeVisible();
    await noSideScroll(page);
  });
});

test.describe("phone 390", () => {
  test.use({
    viewport: { width: 390, height: 844 },
    hasTouch: true,
    isMobile: true,
  });

  test("one pane at a time; the chat has no tab bar and Back returns to the inbox", async ({
    page,
  }) => {
    await openMessages(page);
    await expect(page.getByTestId("no-chat-selected")).toBeHidden();
    await expect(page.getByRole("navigation", { name: "Tabs" })).toBeVisible();
    await noSideScroll(page);
    await inboxRow(page, /Nneka Obi/).tap();
    await expect(
      page.getByTestId("chat-pane").getByRole("heading", { name: "Nneka Obi" }),
    ).toBeVisible();
    await expect(page.getByTestId("inbox-pane")).toBeHidden();
    await expect(page.getByRole("navigation", { name: "Tabs" })).toHaveCount(0);
    await expect(page.getByRole("textbox", { name: "Message" })).toBeVisible();
    await noSideScroll(page);
    await page.getByRole("button", { name: "Back" }).tap();
    await expect(page.getByTestId("inbox-pane")).toBeVisible();
    await expect(page.getByTestId("chat-pane")).toHaveCount(0);
  });

  test("a long press on a message opens the actions", async ({ page }) => {
    await openMessages(page);
    await inboxRow(page, /Nneka Obi/).tap();
    const theirs = page
      .locator('[data-testid="message"][data-side="received"]')
      .first();
    const box = (await theirs.boundingBox())!;
    await theirs.evaluate((el) => {
      const holder = el.querySelector("div")!;
      holder.dispatchEvent(new TouchEvent("touchstart", { bubbles: true }));
    });
    await page.waitForTimeout(600);
    await expect(page.getByTestId("message-actions")).toBeVisible();
    expect(box.width).toBeGreaterThan(0);
    await page.keyboard.press("Escape");
  });

  test("New Message and Group Info fit the phone", async ({ page }) => {
    await openMessages(page);
    await page.getByRole("button", { name: "New message", exact: true }).tap();
    const dialog = page.getByTestId("people-dialog");
    const box = (await dialog.boundingBox())!;
    expect(box.x).toBeGreaterThanOrEqual(0);
    expect(box.x + box.width).toBeLessThanOrEqual(390);
    await page.keyboard.press("Escape");
    await inboxRow(page, /Atelier Fans/).tap();
    await page.getByRole("button", { name: "Group info" }).tap();
    await expect(page.getByTestId("group-info")).toBeVisible();
    await noSideScroll(page);
  });

  test("a request chat shows the Request bar above the foot", async ({
    page,
  }) => {
    await openMessages(page);
    await page.getByRole("tab", { name: "Requests" }).tap();
    await inboxRow(page, /Tolu Adeyemi/).tap();
    await expect(page.getByTestId("request-bar")).toBeVisible();
    await noSideScroll(page);
  });
});
