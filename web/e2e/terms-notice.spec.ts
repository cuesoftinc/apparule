import { expect, test } from "@playwright/test";

// The line on the public pages that the terms change on 25 January 2027. It goes with the notice after that day.
test.use({ storageState: { cookies: [], origins: [] } });

for (const width of [390, 1440])
  test(`at ${width} the terms notice stands clear of the nav, and stays closed once closed`, async ({
    page,
  }) => {
    await page.setViewportSize({ width, height: 844 });
    await page.clock.setFixedTime(new Date("2027-01-10T12:00:00Z"));
    await page.goto("/");
    const notice = page.getByTestId("terms-notice");
    const words = notice
      .getByText("We're updating the Apparule terms on 25 January 2027.")
      .locator("visible=true");
    await expect(words).toBeVisible();
    // Nothing lies over the words or the link: a click reaches the link itself.
    await notice
      .getByRole("link", { name: "Read the terms" })
      .click({ trial: true });
    const [text, nav] = await Promise.all([
      words.boundingBox(),
      page.getByRole("navigation").first().boundingBox(),
    ]);
    expect(text!.y).toBeGreaterThanOrEqual(nav!.y + nav!.height);
    // The hero starts right under the notice: a second gap for the nav pushes its picture off a phone's first screen.
    if (width === 390)
      await expect
        .poll(async () => {
          const [line, band] = await Promise.all([
            page.getByText("The Fashion Social App").first().boundingBox(),
            notice.boundingBox(),
          ]);
          return line!.y - (band!.y + band!.height);
        })
        .toBeLessThan(40);
    await notice.getByRole("button", { name: "Close" }).click();
    await expect(notice).toBeHidden();
    await page.reload();
    await expect(notice).toBeHidden();
  });

test("the terms notice is gone on the day the terms apply", async ({
  page,
}) => {
  await page.clock.setFixedTime(new Date("2027-01-25T12:00:00Z"));
  await page.goto("/");
  await expect(page.getByTestId("terms-notice")).toBeHidden();
});
