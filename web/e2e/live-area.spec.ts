// Live, events and fashion weeks journeys (pages.md D-7, LV1 to LV9) in
// TEST_MODE against the mock server: Runways, a live room, going live and
// ending, events with RSVP and the guest list, creating an event, and fashion
// weeks. Serial: the live store is a module singleton, reseeded before every
// test.
import { expect, test, type Page } from "@playwright/test";

test.describe.configure({ mode: "serial" });

test.beforeEach(async ({ request }) => {
  const res = await request.post("/api/mock/v1/testing/reset-live");
  if (!res.ok()) throw new Error("live store reset failed");
});

async function openAs(page: Page, route: string, actor = "kiki.adeyemi") {
  await page.addInitScript((who) => {
    window.sessionStorage.setItem("apparule.testmode.actor", who);
  }, actor);
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
  await page.goto(route);
}

const docOverflow = (page: Page) =>
  page.evaluate(
    () =>
      document.documentElement.scrollWidth -
      document.documentElement.clientWidth,
  );

test.describe("runways at 1440", () => {
  test.use({ viewport: { width: 1440, height: 900 } });

  test("lists live now, upcoming and fashion weeks, and filters", async ({
    page,
  }) => {
    await openAs(page, "/dashboard/live");
    await expect(page.getByTestId("runways")).toHaveAttribute(
      "data-state",
      "ready",
    );
    await expect(page.getByTestId("live-tile").first()).toBeVisible();
    await expect(page.getByText("Ankara Fittings Live").first()).toBeVisible();
    await expect(page.getByText("Fashion Weeks").first()).toBeVisible();
    const filter = page.getByRole("group", { name: "Filter runways" });
    await filter.getByRole("button", { name: "Upcoming" }).click();
    await expect(page.getByText("No upcoming runways yet")).toBeVisible();
    await filter.getByRole("button", { name: "Live Now" }).click();
    await expect(page.getByTestId("live-tile")).toHaveCount(2);
    expect(await docOverflow(page)).toBeLessThanOrEqual(0);
  });

  test("a live tile opens the room, which sends a comment and closes", async ({
    page,
  }) => {
    await openAs(page, "/dashboard/live");
    await page.getByTestId("live-tile").first().click();
    await page.waitForURL(/\/dashboard\/live\/live-/);
    const room = page.getByRole("dialog");
    await expect(room).toBeVisible();
    await expect(room.getByText("LIVE").first()).toBeVisible();
    const box = room.getByRole("textbox", { name: "Add a comment" });
    await box.fill("Love the colours");
    await room.getByRole("button", { name: "Send comment" }).click();
    await expect(room.getByText("Love the colours")).toBeVisible();
    await page.keyboard.press("Escape");
    await expect(page.getByRole("dialog")).toHaveCount(0);
  });
});

test.describe("go live at 1440", () => {
  test.use({ viewport: { width: 1440, height: 900 } });

  test("a customer is told live is for designers", async ({ page }) => {
    await openAs(page, "/dashboard/live/go");
    await expect(page.getByText("Live is for designers")).toBeVisible();
  });

  test("a designer names it, goes live, sees the room and ends it", async ({
    page,
  }) => {
    await openAs(page, "/dashboard/live/go", "amara.designs");
    await page.getByLabel("Title").fill("Studio Fittings");
    await page.getByRole("button", { name: "Go Live" }).click();
    await page.waitForURL(/\/dashboard\/live\/go\/live-/);
    const bar = page.getByRole("toolbar", { name: "Broadcast controls" });
    await expect(bar).toBeVisible();
    await bar.getByRole("button", { name: "Mute microphone" }).click();
    await expect(
      bar.getByRole("button", { name: "Unmute microphone" }),
    ).toBeVisible();
    await bar.getByRole("button", { name: "End" }).click();
    await page
      .getByRole("dialog", { name: "End Your Live?" })
      .getByRole("button", { name: "End Live" })
      .click();
    await page.waitForURL(/\/summary$/);
    await expect(page.getByTestId("summary-stats")).toBeVisible();
    await expect(page.getByText("Studio Fittings").first()).toBeVisible();
  });

  test("it asks for a title before it starts anything", async ({ page }) => {
    await openAs(page, "/dashboard/live/go", "amara.designs");
    await page.getByRole("button", { name: "Go Live" }).click();
    await expect(page.getByText("Add a title")).toBeVisible();
    expect(page.url()).toMatch(/\/dashboard\/live\/go$/);
  });
});

test.describe("events at 1440", () => {
  test.use({ viewport: { width: 1440, height: 900 } });

  test("the list sits beside the first event, and RSVP moves the count", async ({
    page,
  }) => {
    await openAs(page, "/dashboard/events");
    const list = page.getByRole("list", { name: "Upcoming events" });
    await expect(list.getByRole("link").first()).toBeVisible();
    const detail = page.getByTestId("event-detail");
    await expect(detail).toBeVisible();
    const going = detail.getByRole("button", { name: "Going" });
    await going.click();
    await expect(going).toHaveAttribute("aria-pressed", "true");
    await going.click();
    await expect(going).toHaveAttribute("aria-pressed", "false");
    expect(await docOverflow(page)).toBeLessThanOrEqual(0);
  });

  test("an event opens on its own page and downloads a calendar file", async ({
    page,
  }) => {
    await openAs(page, "/dashboard/events/evt-ankara-night-market");
    await expect(
      page.getByRole("heading", { name: "Ankara Night Market", level: 2 }),
    ).toBeVisible();
    const download = page.waitForEvent("download");
    await page.getByRole("button", { name: "Add to Calendar" }).first().click();
    expect((await download).suggestedFilename()).toMatch(/\.ics$/);
  });

  test("only the host reads the guest list", async ({ page }) => {
    await openAs(page, "/dashboard/events/evt-ankara-night-market/attendees");
    await expect(page.getByText("This event isn't available")).toBeVisible();
  });

  test("a designer creates an event and it opens", async ({ page }) => {
    await openAs(page, "/dashboard/events/new", "amara.designs");
    await page.getByLabel("Event Name").fill("Studio Night");
    await page.getByRole("button", { name: /^Location:/ }).click();
    const place = page.getByRole("dialog", { name: "Location" });
    await place.getByLabel("Venue").fill("Landmark Centre");
    await place.getByLabel("City").fill("Lagos");
    await place.getByLabel("Country").fill("Nigeria");
    await place.getByRole("button", { name: "Done" }).click();
    await page.getByRole("button", { name: "Publish Event" }).click();
    await page.waitForURL(/\/dashboard\/events\/evt-/);
    await expect(
      page.getByRole("heading", { name: "Studio Night", level: 2 }),
    ).toBeVisible();
  });

  test("a customer is told events are for designers", async ({ page }) => {
    await openAs(page, "/dashboard/events/new");
    await expect(page.getByText("Events are for designers")).toBeVisible();
  });
});

test.describe("fashion weeks at 1440", () => {
  test.use({ viewport: { width: 1440, height: 900 } });

  test("lists the weeks and opens one with runways and events", async ({
    page,
  }) => {
    await openAs(page, "/dashboard/fashion-weeks");
    await expect(page.getByTestId("fashion-weeks")).toBeVisible();
    await page.getByText("Africa Fashion Week Nigeria").first().click();
    await expect(page.getByTestId("fashion-week")).toBeVisible();
    await expect(
      page.getByText("Lagos Designers Pop-Up").first(),
    ).toBeVisible();
  });
});

test.describe("narrow widths", () => {
  for (const width of [1024, 390]) {
    test(`runways, events and weeks fit at ${width}`, async ({ page }) => {
      await page.setViewportSize({ width, height: 900 });
      await openAs(page, "/dashboard/live");
      await expect(page.getByTestId("live-tile").first()).toBeVisible();
      expect(await docOverflow(page)).toBeLessThanOrEqual(0);
      for (const route of ["/dashboard/events", "/dashboard/fashion-weeks"]) {
        await page.goto(route);
        // <main> is the page; the first [data-testid] is the nav rail slot, hidden below the tablet width
        await expect(page.locator("main")).toBeVisible();
        await page.waitForLoadState("networkidle");
        expect(await docOverflow(page)).toBeLessThanOrEqual(0);
      }
    });
  }
});

for (const [width, height, docked] of [
  [744, 1133, false],
  [834, 1194, false],
  [1024, 768, true],
  [1280, 800, true],
] as const) {
  test.describe(`live room at ${width}`, () => {
    test.use({ viewport: { width, height }, hasTouch: width < 1024 });

    test("the card is 9:16 and the chat docks beside it, or under it below 880", async ({
      page,
    }) => {
      await openAs(page, "/dashboard/live");
      await page.getByTestId("live-tile").first().click();
      await page.waitForURL(/\/dashboard\/live\/live-/);
      const card = (await page.getByTestId("live-card").boundingBox())!;
      const pane = (await page.getByTestId("live-chat-pane").boundingBox())!;
      expect(Math.abs(card.width / card.height - 9 / 16)).toBeLessThan(0.01);
      if (docked) {
        expect(pane.x).toBeGreaterThanOrEqual(card.x + card.width);
        expect(Math.abs(pane.height - card.height)).toBeLessThan(2);
      } else {
        expect(pane.y).toBeGreaterThanOrEqual(card.y + card.height - 1);
        expect(Math.abs(pane.width - card.width)).toBeLessThan(2);
      }
      expect(pane.y + pane.height).toBeLessThanOrEqual(height + 1);
      await expect(
        page
          .getByTestId("live-chat-pane")
          .getByRole("textbox", { name: "Add a comment" }),
      ).toBeVisible();
    });
  });
}
