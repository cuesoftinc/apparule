// Web area 6 — Orders and Request an Outfit (Figma Web 06), in TEST_MODE
// against the mock server. Read-only journeys run on the seeded orders; the
// ones that write open their own request on a post no other spec uses.
import {
  expect as baseExpect,
  test,
  type APIRequestContext,
  type Page,
} from "@playwright/test";
import { addPickup, chooseShipping } from "./shipping-choice";
import { holdMockStore } from "./store-lock";

holdMockStore();
// the journeys that write change the orders the read-only ones list: the file runs in one worker, in order
test.describe.configure({ mode: "default" });

// the dev server compiles routes on first visit, so waits are generous
const expect = baseExpect.configure({ timeout: 15_000 });

const SIZES = {
  wide: { width: 1440, height: 900 },
  tablet: { width: 1024, height: 768 },
  phone: { width: 390, height: 844 },
};

async function signIn(page: Page, actor?: string) {
  // the dev-only Next indicator sits over the composer's Send button
  await page.addInitScript(() => {
    const hide = () => {
      const style = document.createElement("style");
      style.textContent = "nextjs-portal{display:none!important}";
      document.head.appendChild(style);
    };
    if (document.head) hide();
    else document.addEventListener("DOMContentLoaded", hide);
  });
  if (actor) {
    await page.addInitScript((a) => {
      window.sessionStorage.setItem("apparule.testmode.actor", a);
    }, actor);
  }
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
}

const DELIVERY = {
  recipient_name: "Kiki Adeyemi",
  phone: "+2348012345678",
  line1: "14 Adeola Odeku St",
  city: "Lagos",
  state: "Lagos",
  country: "NG",
};

async function openRequest(
  request: APIRequestContext,
  postId: string,
  key: string,
) {
  const res = await request.post(`/api/mock/v1/posts/${postId}/requests`, {
    headers: { "x-mock-actor": "kiki.adeyemi", "idempotency-key": key },
    data: {
      session_id: "sess-recent-scan",
      notes: "Orders area fixture",
      delivery: DELIVERY,
    },
  });
  expect(res.status()).toBe(201);
  return (await res.json()) as { id: string; designer: { username: string } };
}

test.describe("list and open pane", () => {
  test.use({ viewport: SIZES.wide });

  test("1440: the list is 400px wide with the first order open beside it", async ({
    page,
  }) => {
    await signIn(page);
    await page.goto("/dashboard/orders");
    const list = page.getByTestId("orders-list-pane");
    await expect(page.getByTestId("orders-list")).toBeVisible();
    const box = await list.boundingBox();
    expect(Math.abs(box!.width - 400)).toBeLessThanOrEqual(2);
    // the index opens the first order in the pane beside the list
    const pane = page.getByTestId("order-detail");
    await expect(pane).toBeVisible();
    const paneBox = await pane.boundingBox();
    expect(paneBox!.x).toBeGreaterThanOrEqual(box!.x + box!.width - 2);
    // the actions sit at the foot of the pane
    const actions = pane.getByRole("button").last();
    const actionBox = await actions.boundingBox();
    expect(actionBox!.y + actionBox!.height).toBeGreaterThan(900 - 80);
  });

  test("filter chips narrow the list and a card opens its order", async ({
    page,
  }) => {
    await signIn(page);
    await page.goto("/dashboard/orders");
    const list = page.getByTestId("orders-list");
    await expect(list.getByRole("link").first()).toBeVisible();
    const all = await list.getByRole("link").count();
    await page.getByRole("button", { name: "Completed" }).click();
    const completed = await list.getByRole("link").count();
    expect(completed).toBeGreaterThan(0);
    expect(completed).toBeLessThan(all);
    await expect(list.getByText("In Progress", { exact: true })).toHaveCount(0);
    await page.getByRole("button", { name: "In Progress" }).click();
    await expect(list.getByText("Delivered", { exact: true })).toHaveCount(0);
    await page.getByRole("button", { name: "All" }).click();
    await list.getByRole("link", { name: /Order APR-1042/ }).click();
    await page.waitForURL("**/dashboard/orders/req-apr-1042");
    await expect(
      page.getByRole("heading", { name: "Order APR-1042" }),
    ).toBeVisible();
    await expect(page.getByTestId("order-banner")).toContainText(
      "is making your outfit",
    );
  });

  test("the summary card opens the details with the frozen snapshot", async ({
    page,
  }) => {
    await signIn(page);
    await page.goto("/dashboard/orders/req-apr-1042");
    await page
      .getByRole("region", { name: "Order APR-1042" })
      .getByRole("link", { name: /Order APR-1042/ })
      .click();
    await page.waitForURL("**/details");
    await expect(page.getByText("Measurements", { exact: true })).toBeVisible();
    await expect(page.getByText(/Snapshot · \d+ values/)).toBeVisible();
    await expect(page.getByText("Delivery", { exact: true })).toBeVisible();
    await expect(page.getByTestId("snapshot-values")).toContainText(" in · ");
  });

  test("an order that is not yours says so", async ({ page }) => {
    await signIn(page);
    await page.goto("/dashboard/orders/req-does-not-exist");
    await expect(page.getByText("You can't view this order")).toBeVisible();
    await page
      .getByRole("button", { name: "Back to Orders", exact: true })
      .click();
    await page.waitForURL("**/dashboard/orders");
  });

  test("a designer sees the customer side switch and the designer list", async ({
    page,
  }) => {
    await signIn(page, "tunde.o");
    await page.goto("/dashboard/orders");
    await page.getByRole("tab", { name: "As Designer" }).click();
    const list = page.getByTestId("orders-list");
    await expect(
      list.getByText(/Customer · kiki.adeyemi/).first(),
    ).toBeVisible();
    await list.getByRole("link", { name: /Order APR-1031/ }).click();
    await expect(page.getByTestId("order-banner")).toContainText("New request");
    await expect(
      page.getByRole("button", { name: "Send Quote" }),
    ).toBeVisible();
  });

  test("keyboard: tabs, chips and cards take focus with a visible ring", async ({
    page,
  }) => {
    await signIn(page);
    await page.goto("/dashboard/orders");
    const chip = page.getByRole("button", { name: "In Progress" });
    await chip.focus();
    await expect(chip).toBeFocused();
    await page.keyboard.press("Enter");
    await expect(chip).toHaveAttribute("aria-pressed", "true");
    const card = page.getByTestId("orders-list").getByRole("link").first();
    await card.focus();
    const outline = await card.evaluate(
      (el) => getComputedStyle(el).outlineStyle,
    );
    expect(outline).not.toBe("none");
    expect(await card.evaluate((el) => getComputedStyle(el).cursor)).toBe(
      "pointer",
    );
  });
});

test.describe("a request goes through its steps", () => {
  test.use({ viewport: SIZES.wide });

  test("pay, message, dispute from the thread menu, and the designer's side", async ({
    page,
    request,
  }) => {
    const order = await openRequest(
      request,
      "post-fabric-drop",
      "e2e-area6-fabric",
    );
    // the designer quotes through the actor seam
    const quote = await request.post(
      `/api/mock/v1/requests/${order.id}/quote`,
      {
        headers: { "x-mock-actor": order.designer.username },
        data: { quote_cents: 9_000_000, currency: "NGN", due_at: "2026-12-30" },
      },
    );
    expect(quote.status()).toBe(200);
    await addPickup(request, order.designer.username);

    await signIn(page);
    await page.goto(`/dashboard/orders/${order.id}`);
    await expect(page.getByTestId("order-banner")).toContainText(
      "Quote received",
    );
    await chooseShipping(page);
    await page.getByRole("button", { name: /^Pay ₦/ }).click();
    await expect(page.getByTestId("order-banner")).toContainText(
      "Payment received",
    );

    // thread: the draft sends, the scripted reply follows
    await page.getByRole("button", { name: "Message Designer" }).click();
    await page.waitForURL("**/thread");
    await page.getByLabel(/^Message /).fill("Thank you!");
    await page.getByRole("button", { name: "Send", exact: true }).click();
    await expect(page.getByText("Thank you!")).toBeVisible();
    await expect(page.getByTestId("order-card")).toBeVisible();
    await page.getByRole("link", { name: "View Order" }).click();
    await page.waitForURL(`**/dashboard/orders/${order.id}`);

    // dispute: the thread menu opens the pane, a failed submit keeps the form
    await page.goto(`/dashboard/orders/${order.id}/thread`);
    await page.getByRole("button", { name: "Order options" }).click();
    await page.getByText("Open a Dispute").click();
    await page.waitForURL("**/dispute");
    await expect(page.getByTestId("submit-dispute")).toBeDisabled();
    await page.getByRole("combobox", { name: "Dispute reason" }).click();
    await page.getByRole("option", { name: "Not as described" }).click();
    await page
      .getByLabel("Details")
      .fill("The print is not the one in the post.");
    await page.route("**/api/mock/v1/requests/*/dispute", (route) =>
      route.abort(),
    );
    await page.getByTestId("submit-dispute").click();
    await expect(page.getByText("Couldn't submit your dispute")).toBeVisible();
    await expect(page.getByLabel("Details")).toHaveValue(
      "The print is not the one in the post.",
    );
    await page.unroute("**/api/mock/v1/requests/*/dispute");
    await page.getByTestId("submit-dispute").click();
    await page.waitForURL(`**/dashboard/orders/${order.id}`);
    await expect(page.getByTestId("order-banner")).toContainText(
      "Dispute open",
    );
    await expect(
      page.getByRole("button", { name: "Message Support" }),
    ).toBeVisible();
  });

  test("confirm delivery releases the payout and ends on a green timeline", async ({
    page,
    request,
  }) => {
    const order = await openRequest(
      request,
      "post-atelier-abuja",
      "e2e-area6-abuja",
    );
    const designer = { "x-mock-actor": order.designer.username };
    await request.post(`/api/mock/v1/requests/${order.id}/quote`, {
      headers: designer,
      data: { quote_cents: 4_000_000, currency: "NGN", due_at: "2026-12-30" },
    });
    await addPickup(request, order.designer.username);
    await signIn(page);
    await page.goto(`/dashboard/orders/${order.id}`);
    await chooseShipping(page);
    await page.getByRole("button", { name: /^Pay ₦/ }).click();
    await expect(page.getByTestId("order-banner")).toContainText(
      "Payment received",
    );
    for (const status of ["in_progress", "shipped"]) {
      await request.post(`/api/mock/v1/requests/${order.id}/status`, {
        headers: designer,
        data: { status },
      });
    }
    await page.reload();
    await page.getByRole("button", { name: "Confirm Delivery" }).click();
    await page
      .getByRole("dialog")
      .getByRole("button", { name: "Confirm Delivery" })
      .click();
    await expect(page.getByTestId("order-banner")).toContainText("Delivered");
    const dots = await page
      .getByTestId("order-timeline")
      .locator("[data-dot]")
      .evaluateAll((els) => els.map((el) => el.getAttribute("data-dot")));
    expect(new Set(dots)).toEqual(new Set(["done"]));
    // a delivered order is closed to disputes and asks for a rating
    await expect(
      page.getByRole("button", { name: "Rate This Order" }),
    ).toBeVisible();
    await expect(
      page.getByRole("button", { name: "Open a Dispute" }),
    ).toHaveCount(0);
  });

  test("the designer declines with a reason from the centred dialog", async ({
    page,
    request,
  }) => {
    const order = await openRequest(
      request,
      "post-evening-gown",
      "e2e-area6-evening",
    );
    await signIn(page, order.designer.username);
    await page.goto(`/dashboard/orders/${order.id}`);
    await page.getByRole("button", { name: "Decline", exact: true }).click();
    const dialog = page.getByRole("dialog", { name: "Decline Request" });
    const box = await dialog.boundingBox();
    // centred card: in the dimmed room beside the 72 px rail
    // (src/design/dialog-centre.test.ts), equal space left and right of it
    expect(
      Math.abs(box!.x - 72 - (1440 - box!.x - box!.width)),
    ).toBeLessThanOrEqual(2);
    const submit = dialog.getByRole("button", { name: "Decline Request" });
    await expect(submit).toBeDisabled();
    await dialog.getByRole("combobox", { name: "Decline reason" }).click();
    const menu = page.getByRole("listbox");
    await expect(menu).toBeVisible();
    const menuBox = await menu.boundingBox();
    expect(menuBox!.y).toBeGreaterThanOrEqual(0);
    expect(menuBox!.y + menuBox!.height).toBeLessThanOrEqual(900);
    await page.getByRole("option", { name: "Budget too low" }).click();
    await dialog
      .getByLabel("Note (optional)")
      .fill("Sorry, not at that budget.");
    await submit.click();
    await expect(page.getByTestId("order-banner")).toContainText("declined");
    await expect(
      page.getByText("Declined", { exact: true }).first(),
    ).toBeVisible();
  });
});

test.describe("request an outfit", () => {
  test.use({ viewport: SIZES.wide });
  // the second test answers to the request the first one files
  test.describe.configure({ mode: "serial" });

  let stepperOrder = "";

  async function designerOf(request: APIRequestContext) {
    const res = await request.get(`/api/mock/v1/requests/${stepperOrder}`, {
      headers: { "x-mock-actor": "kiki.adeyemi" },
    });
    return ((await res.json()) as { designer: { username: string } }).designer
      .username;
  }

  async function openQuoteDialog(page: Page, request: APIRequestContext) {
    await signIn(page, await designerOf(request));
    await page.goto(`/dashboard/orders/${stepperOrder}`);
    await page.getByRole("button", { name: /^(Send|Edit) Quote$/ }).click();
    await page.getByLabel("Due date").click();
    const picker = page.getByTestId("date-picker");
    await expect(picker).toBeVisible();
    return picker;
  }

  async function openStepper(page: Page) {
    await signIn(page);
    await page.goto("/p/post-bridal-gown");
    await page
      .getByRole("button", { name: "Request this outfit" })
      .first()
      .click();
  }

  test("three steps, stale warning, and the request lands in Orders", async ({
    page,
  }) => {
    await openStepper(page);
    await expect(page.getByTestId("stepper-step-1")).toBeVisible();
    await expect(page.getByText("New Request · 1 of 3")).toBeVisible();
    // the oldest snapshot warns, the newest does not
    await page.getByRole("radio").last().click();
    await expect(
      page.getByText("This snapshot is over 90 days old"),
    ).toBeVisible();
    await page.getByRole("radio").first().click();
    await expect(
      page.getByText("This snapshot is over 90 days old"),
    ).toHaveCount(0);
    await page.getByRole("button", { name: "Continue" }).click();

    await expect(page.getByTestId("stepper-step-2")).toBeVisible();
    await expect(page.getByLabel("Recipient Name")).toHaveValue(/Kiki/);
    await page.getByLabel("Budget").fill("52000");
    await page.getByLabel("Notes").fill("Orders area walk");
    await page.getByRole("button", { name: "Continue" }).click();

    await expect(page.getByTestId("stepper-step-3")).toBeVisible();
    await expect(page.getByText("₦52,000")).toBeVisible();
    await page.getByTestId("stepper-submit").click();
    await expect(page.getByText("Request sent", { exact: true })).toBeVisible();
    await page.getByRole("link", { name: "View Order" }).click();
    await page.waitForURL("**/dashboard/orders/*");
    stepperOrder = page.url().split("/").pop()!;
    await expect(page.getByTestId("order-banner")).toContainText(
      "Waiting for a quote",
    );
  });

  test("a second request for the same outfit answers with View Orders", async ({
    page,
  }) => {
    await openStepper(page);
    await page.getByRole("button", { name: "Continue" }).click();
    await page.getByRole("button", { name: "Continue" }).click();
    await page.getByTestId("stepper-submit").click();
    await expect(
      page.getByText("You already have an open request for this outfit."),
    ).toBeVisible();
    await page.getByRole("button", { name: "View Orders" }).click();
    await page.waitForURL("**/dashboard/orders");
  });

  test("the designer quotes from the dialog; the due-date calendar takes the click", async ({
    page,
    request,
  }) => {
    const picker = await openQuoteDialog(page, request);
    await picker.getByRole("button", { name: "Next month" }).click();
    await picker
      .getByRole("button", { name: "15", exact: true })
      .first()
      .click();
    const dialog = page.getByRole("dialog", { name: "Send Quote" });
    await dialog.getByLabel("Quote amount").fill("58000");
    await dialog.getByRole("button", { name: "Send Quote" }).click();
    await expect(page.getByTestId("order-banner")).toContainText("Quote sent");
    await expect(page.getByText("₦58,000").first()).toBeVisible();
  });

  test("the calendar panel keeps the master anatomy", async ({
    page,
    request,
  }) => {
    const picker = await openQuoteDialog(page, request);
    const panel = picker.locator("xpath=..");
    const anatomy = await panel.evaluate((el) => {
      const grid = el.querySelector(".grid-cols-7")!;
      const days = [...grid.querySelectorAll("button")];
      const sample = days[Math.floor(days.length / 2)] as HTMLElement;
      return {
        padding: getComputedStyle(el).padding,
        rowGap: getComputedStyle(grid).rowGap,
        weekLabels: [...grid.children].slice(0, 7).map((c) => c.textContent),
        w: sample.offsetWidth,
        h: sample.offsetHeight,
        fontSize: getComputedStyle(sample).fontSize,
      };
    });
    expect(anatomy.padding).toBe("16px");
    expect(anatomy.rowGap).toBe("8px");
    expect(anatomy.weekLabels).toEqual(["S", "M", "T", "W", "T", "F", "S"]);
    expect([anatomy.w, anatomy.h, anatomy.fontSize]).toEqual([36, 32, "13px"]);
  });

  for (const height of [900, 700]) {
    test(`the calendar stays inside a 1440×${height} viewport`, async ({
      page,
      request,
    }) => {
      await page.setViewportSize({ width: 1440, height });
      const picker = await openQuoteDialog(page, request);
      const box = await picker.locator("xpath=..").boundingBox();
      expect(box!.y).toBeGreaterThanOrEqual(0);
      expect(box!.y + box!.height).toBeLessThanOrEqual(height);
    });
  }

  test("a failed read of the snapshots offers Try Again", async ({ page }) => {
    await signIn(page);
    await page.goto("/p/post-bridal-gown");
    await page.route("**/api/mock/v1/me/sessions*", (route) => route.abort());
    await page
      .getByRole("button", { name: "Request this outfit" })
      .first()
      .click();
    await expect(
      page.getByText("Couldn't load your measurements"),
    ).toBeVisible();
    await page.unroute("**/api/mock/v1/me/sessions*");
    await page.getByRole("button", { name: "Try Again" }).click();
    await expect(page.getByRole("radio").first()).toBeVisible();
  });
});

test.describe("widths", () => {
  test("1024: the list and the open pane sit side by side beside the narrow rail", async ({
    page,
  }) => {
    await page.setViewportSize(SIZES.tablet);
    await signIn(page);
    await page.goto("/dashboard/orders/req-apr-1042");
    await expect(page.getByTestId("orders-list-pane")).toBeVisible();
    await expect(page.getByTestId("order-detail")).toBeVisible();
    const overflow = await page.evaluate(
      () => document.documentElement.scrollWidth > window.innerWidth,
    );
    expect(overflow).toBe(false);
  });

  test("390: the list stands alone, a card opens the pane alone, back returns", async ({
    page,
  }) => {
    await page.setViewportSize(SIZES.phone);
    await signIn(page);
    await page.goto("/dashboard/orders");
    await expect(page.getByTestId("orders-list")).toBeVisible();
    await expect(page.getByTestId("order-detail")).toBeHidden();
    await page.getByTestId("orders-list").getByRole("link").first().click();
    await page.waitForURL(/\/dashboard\/orders\/req-/);
    await expect(page.getByTestId("order-detail")).toBeVisible();
    await expect(page.getByTestId("orders-list")).toBeHidden();
    const overflow = await page.evaluate(
      () => document.documentElement.scrollWidth > window.innerWidth,
    );
    expect(overflow).toBe(false);
    await page.getByRole("button", { name: "Back to orders" }).click();
    await page.waitForURL("**/dashboard/orders");
    await expect(page.getByTestId("orders-list")).toBeVisible();
  });

  test("reduced motion: the timeline's current dot does not pulse", async ({
    page,
  }) => {
    await page.setViewportSize(SIZES.wide);
    await page.emulateMedia({ reducedMotion: "reduce" });
    await signIn(page);
    await page.goto("/dashboard/orders/req-apr-1042");
    const dot = page
      .getByTestId("order-timeline")
      .locator("[data-dot='current'] > div > span")
      .first();
    await expect(dot).toBeVisible();
    const animation = await dot.evaluate(
      (el) => getComputedStyle(el).animationName,
    );
    expect(animation).toBe("none");
  });
});

test("every order state paints in Light and Dark without a console error", async ({
  page,
}) => {
  const errors: string[] = [];
  page.on("pageerror", (e) => errors.push(e.message));
  await page.setViewportSize(SIZES.wide);
  await signIn(page);
  for (const id of [
    "req-apr-1031",
    "req-apr-1033",
    "req-apr-1036",
    "req-apr-1042",
    "req-apr-1058",
    "req-apr-1018",
    "req-apr-1012",
    "req-apr-1009",
    "req-apr-1005",
  ]) {
    for (const theme of ["light", "dark"]) {
      await page.evaluate(
        (t) => localStorage.setItem("apparule.theme", t),
        theme,
      );
      await page.goto(`/dashboard/orders/${id}`);
      await expect(page.getByTestId("order-banner")).toBeVisible();
    }
  }
  expect(errors).toEqual([]);
});
