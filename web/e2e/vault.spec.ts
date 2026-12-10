// B4 vault journeys (Figma file A, Web pages 07), TEST_MODE against the
// in-app mock server. Serial: the mock store is shared, so each journey
// builds on the one before it.
import { expect, test, type Page } from "@playwright/test";
import { answerPhotoConsent, dismissPhotoConsent } from "./photo-consent";
import { holdMockStore } from "./store-lock";

holdMockStore();

test.describe.configure({ mode: "serial" });

test.beforeAll(async ({ request }) => {
  const res = await request.post("/api/mock/v1/testing/reset");
  if (!res.ok()) throw new Error("mock store reset failed");
});

const TINY_JPEG = Buffer.from(
  "/9j/4AAQSkZJRgABAQEAYABgAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/wAALCAABAAEBAREA/8QAFAABAAAAAAAAAAAAAAAAAAAACf/EABQQAQAAAAAAAAAAAAAAAAAAAAD/2gAIAQEAAD8AVN//2Q==",
  "base64",
);

const jpeg = (name: string) => ({
  name,
  mimeType: "image/jpeg",
  buffer: TINY_JPEG,
});

async function signIn(page: Page) {
  await answerPhotoConsent(page);
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
}

async function openVault(page: Page) {
  // Imperial to start; a pick made in the page survives reloads.
  await page.addInitScript(() => {
    if (!localStorage.getItem("apparule.unit_system"))
      localStorage.setItem("apparule.unit_system", "imperial");
  });
  await page.goto("/dashboard/vault");
  await expect(page.getByTestId("measurements-panel")).toBeVisible();
}

async function toUpload(page: Page) {
  await page.getByTestId("vault-retake").click();
  await page.getByTestId("capture-option-photo-upload").click();
  await expect(
    page.getByRole("dialog", { name: "Upload Two Photos" }),
  ).toBeVisible();
}

test.describe("desktop", () => {
  test.use({ viewport: { width: 1440, height: 900 } });

  test("the page: both columns, the unit switch, the set switch", async ({
    page,
  }) => {
    await signIn(page);
    await openVault(page);
    await expect(page.getByTestId("body-panel")).toBeVisible();
    await expect(page.getByText("Measured 12 days ago")).toBeVisible();
    await expect(page.getByText("Built from Your 2 Photos")).toBeVisible();
    await expect(page.getByTestId("measure-row-shoulder")).toContainText("in");
    // Save to Vault waits for a scan to save: no dead control at rest.
    await expect(page.getByTestId("save-to-vault")).toBeDisabled();

    await page.getByRole("button", { name: "Centimetres" }).click();
    await expect(page.getByTestId("measure-row-shoulder")).toContainText("cm");
    await expect(page.getByTestId("height-stat")).toContainText("cm");
    await page.reload();
    await expect(
      page.getByRole("button", { name: "Centimetres" }),
    ).toHaveAttribute("aria-pressed", "true");
    await page.getByRole("button", { name: "Inches" }).click();

    await page.getByRole("button", { name: "Men", exact: true }).click();
    await expect(page.getByTestId("measure-row-chest")).toBeVisible();
    await page.getByRole("button", { name: "Women", exact: true }).click();
    await expect(page.getByTestId("measure-row-bust")).toBeVisible();
  });

  test("capture: photos, height, checking, a quality fix, results, save", async ({
    page,
  }) => {
    await signIn(page);
    await openVault(page);
    await toUpload(page);
    await expect(page.getByTestId("measure-me")).toBeDisabled();

    await page
      .getByTestId("capture-file-front")
      .setInputFiles(jpeg("front.jpg"));
    await page
      .getByTestId("capture-file-side")
      .setInputFiles(jpeg("fixture-arms_position.jpg"));
    await expect(page.getByTestId("measure-me")).toBeEnabled();
    await page.getByTestId("measure-me").click();

    // Your Height: prefilled from the latest scan (168 cm = 5 ft 6 in).
    const height = page.getByRole("dialog", { name: "Your Height" });
    await expect(height).toContainText("Step 1 of 2 · Height");
    await expect(page.getByTestId("height-field-ft")).toHaveValue("5");
    await expect(page.getByTestId("height-field-in")).toHaveValue("6");
    await height.getByRole("button", { name: "Continue" }).click();

    await expect(page.getByTestId("capture-processing")).toBeVisible();

    // The Fix state: back on the photos, the front kept, the side to redo.
    const rows = page.getByTestId("qc-rows");
    await expect(rows).toBeVisible({ timeout: 8_000 });
    await expect(rows).toContainText("Whole body in frame");
    await expect(rows).toContainText("Arms are hiding your waist line");
    await expect(page.getByAltText("Front Photo preview")).toBeVisible();
    await expect(page.getByTestId("measure-me")).toBeDisabled();

    await page.getByTestId("capture-file-side").setInputFiles(jpeg("side.jpg"));
    await expect(page.getByTestId("qc-rows")).toHaveCount(0);
    await page.getByTestId("measure-me").click();
    await page.getByRole("button", { name: "Continue" }).click();

    // Results wait on the page; nothing is saved yet.
    await expect(page.getByTestId("save-to-vault")).toBeEnabled({
      timeout: 8_000,
    });
    await expect(page.getByRole("dialog")).toHaveCount(0);
    await expect(page.getByTestId("confidence-summary")).toBeVisible();

    await page.getByTestId("save-to-vault").click();
    await expect(page.getByText("Saved to your vault")).toBeVisible();
    await expect(page.getByTestId("save-to-vault")).toBeDisabled();

    // Saved for real: it survives a reload and heads the history.
    await page.reload();
    await page.getByTestId("measure-row-shoulder").click();
    await expect(
      page.getByTestId("history-list").getByRole("radio"),
    ).toHaveCount(4);
  });

  test("capture: a failed upload shows the error card and Try Again recovers", async ({
    page,
  }) => {
    await signIn(page);
    await openVault(page);
    await toUpload(page);
    await page
      .getByTestId("capture-file-front")
      .setInputFiles(jpeg("front.jpg"));
    await page.getByTestId("capture-file-side").setInputFiles(jpeg("side.jpg"));
    await page.getByTestId("measure-me").click();

    // The first send and its three retries (1, 2 and 4 s apart) all fail.
    let failures = 4;
    await page.route("**/api/mock/v1/me/sessions", async (route) => {
      if (route.request().method() === "POST" && failures-- > 0) {
        await route.abort("connectionfailed");
        return;
      }
      await route.fallback();
    });
    await page.getByRole("button", { name: "Continue" }).click();

    const card = page.getByTestId("upload-error-dialog");
    await expect(card).toContainText("Couldn’t upload your photos", {
      timeout: 15_000,
    });
    await expect(card).toContainText("Try Again sends the same two photos.");
    await card.getByRole("button", { name: "Try Again" }).click();
    await expect(page.getByTestId("save-to-vault")).toBeEnabled({
      timeout: 8_000,
    });
    // Discard the scan so the next journey starts from the saved sessions.
    await page.getByTestId("vault-retake").click();
    await expect(
      page.getByRole("dialog", { name: "Take Measurements" }),
    ).toBeVisible();
  });

  test("capture: photos whose measuring failed say so, and Try Again measures them", async ({
    page,
  }) => {
    await signIn(page);
    await openVault(page);
    await toUpload(page);
    // The fixture fails the measuring for the first key that sends these
    // photos and for every replay of it, as api/common answers.
    await page
      .getByTestId("capture-file-front")
      .setInputFiles(jpeg("pipeline_busy-front.jpg"));
    await page
      .getByTestId("capture-file-side")
      .setInputFiles(jpeg("pipeline_busy-side.jpg"));
    await page.getByTestId("measure-me").click();
    await page.getByRole("button", { name: "Continue" }).click();
    const card = page.getByTestId("upload-error-dialog");
    await expect(card).toContainText("Couldn’t measure your photos", {
      timeout: 15_000,
    });
    await expect(card).not.toContainText("connection");
    await card.getByRole("button", { name: "Try Again" }).click();
    await expect(page.getByTestId("save-to-vault")).toBeEnabled({
      timeout: 8_000,
    });
    await page.getByTestId("vault-retake").click();
    await expect(
      page.getByRole("dialog", { name: "Take Measurements" }),
    ).toBeVisible();
  });

  test("a wrong file type marks the tile with the rule", async ({ page }) => {
    await signIn(page);
    await openVault(page);
    await toUpload(page);
    await page.getByTestId("capture-file-front").setInputFiles({
      name: "front.gif",
      mimeType: "image/gif",
      buffer: Buffer.from("GIF89a"),
    });
    await expect(page.getByRole("alert")).toContainText(
      "Use a JPEG, PNG or WebP under 10 MB",
    );
    await expect(page.getByTestId("measure-me")).toBeDisabled();
  });

  test("manual entry: height in feet and inches or centimetres, saved to the vault", async ({
    page,
  }) => {
    await signIn(page);
    await openVault(page);
    await page.getByTestId("vault-retake").click();
    await page.getByTestId("capture-option-manual-entry").click();
    const dialog = page.getByTestId("manual-entry-dialog");
    await expect(dialog).toBeVisible();

    // A height outside the range is an error and blocks the save.
    await page.getByTestId("manual-height-ft").fill("8");
    await page.getByTestId("manual-height-in").fill("2");
    await expect(dialog.getByRole("alert")).toContainText(
      "Enter a height from 3 ft 3 in to 7 ft 7 in.",
    );
    await expect(page.getByTestId("manual-save")).toBeDisabled();

    await dialog.getByRole("button", { name: "cm" }).click();
    await page.getByTestId("manual-height-cm").fill("173");
    await expect(dialog.getByRole("alert")).toHaveCount(0);
    await page.getByTestId("manual-waist").fill("81.3");
    await page.getByTestId("manual-save").click();
    await expect(page.getByText("Saved to your vault")).toBeVisible();
    await expect(dialog).toHaveCount(0);

    // The next form starts in centimetres: the last pick is remembered.
    await page.getByTestId("vault-retake").click();
    await page.getByTestId("capture-option-manual-entry").click();
    await expect(page.getByTestId("manual-height-cm")).toHaveValue("173");
  });

  test("history: pick a session, delete it; export downloads a file", async ({
    page,
  }) => {
    await signIn(page);
    await openVault(page);
    await page.getByTestId("measure-row-shoulder").click();
    const list = page.getByTestId("history-list");
    await expect(list).toBeVisible();
    const before = await list.getByRole("radio").count();

    const csv = page.waitForEvent("download");
    await page.getByRole("button", { name: "Export CSV" }).click();
    expect((await csv).suggestedFilename()).toMatch(
      /^apparule-session-\d{4}-\d{2}-\d{2}\.csv$/,
    );

    await list.getByRole("radio").nth(1).click();
    await expect(list.getByRole("radio").nth(1)).toHaveAttribute(
      "aria-checked",
      "true",
    );
    await page.getByTestId("history-delete").click();
    await expect(list.getByRole("radio")).toHaveCount(before - 1);
  });

  test("height: the stat opens Edit Height and keeps the choice", async ({
    page,
  }) => {
    await signIn(page);
    await openVault(page);
    await page.getByTestId("height-stat").click();
    await expect(page.getByTestId("edit-height-dialog")).toBeVisible();
    await page.getByTestId("height-field-ft").fill("6");
    await page.getByTestId("height-field-in").fill("0");
    await page.getByRole("button", { name: "Save Height" }).click();
    await expect(page.getByTestId("height-stat")).toContainText("6 ft 0 in");
    await page.reload();
    await expect(page.getByTestId("height-stat")).toContainText("6 ft 0 in");
  });

  test("keyboard: Retake opens by keyboard, Escape closes and focus returns", async ({
    page,
  }) => {
    await signIn(page);
    await openVault(page);
    await dismissPhotoConsent(page);
    await page.getByTestId("vault-retake").focus();
    await page.keyboard.press("Enter");
    const dialog = page.getByRole("dialog", { name: "Take Measurements" });
    await expect(dialog).toBeVisible();
    await page.keyboard.press("Tab");
    await expect(dialog.locator(":focus")).toHaveCount(1);
    await page.keyboard.press("Escape");
    await expect(dialog).toHaveCount(0);
    await expect(page.getByTestId("vault-retake")).toBeFocused();
  });

  test("controls show a pointer, a hover state and a focus ring", async ({
    page,
  }) => {
    await signIn(page);
    await openVault(page);
    const row = page.getByTestId("measure-row-shoulder");
    await expect(row).toHaveCSS("cursor", "pointer");
    const rest = await row.evaluate(
      (el) => getComputedStyle(el).backgroundColor,
    );
    await row.hover();
    await expect
      .poll(() => row.evaluate((el) => getComputedStyle(el).backgroundColor))
      .not.toBe(rest);
    await page.getByTestId("vault-retake").focus();
    await page.keyboard.press("Tab");
    const outline = await page
      .locator(":focus")
      .evaluate((el) => getComputedStyle(el).outlineStyle);
    expect(outline).toBe("solid");
  });

  test("reduced motion: the checking bar does not animate", async ({
    page,
  }) => {
    await page.emulateMedia({ reducedMotion: "reduce" });
    await signIn(page);
    await openVault(page);
    await toUpload(page);
    await page
      .getByTestId("capture-file-front")
      .setInputFiles(jpeg("front.jpg"));
    await page.getByTestId("capture-file-side").setInputFiles(jpeg("side.jpg"));
    await page.getByTestId("measure-me").click();
    await page.getByRole("button", { name: "Continue" }).click();
    const bar = page
      .getByTestId("capture-processing")
      .locator("div.bg-accent-start");
    await expect(bar).toHaveCSS("transition-property", "none");
  });
});

test.describe("tablet and phone", () => {
  test("1024: both columns beside the compact rail", async ({ page }) => {
    await page.setViewportSize({ width: 1024, height: 768 });
    await signIn(page);
    await openVault(page);
    await expect(page.getByTestId("body-panel")).toBeVisible();
    await expect(page.getByTestId("measurements-panel")).toBeVisible();
    const overflow = await page.evaluate(
      () => document.documentElement.scrollWidth - window.innerWidth,
    );
    expect(overflow).toBeLessThanOrEqual(0);
  });

  test("390: one column, the measurements first, dialogs fit as centred cards", async ({
    page,
  }) => {
    await page.setViewportSize({ width: 390, height: 844 });
    await signIn(page);
    await openVault(page);
    await expect(page.getByTestId("measurements-panel")).toBeVisible();
    await expect(page.getByText("3D Preview")).toBeHidden();
    await expect(
      page.getByRole("heading", { name: "Your Measurements" }),
    ).toBeVisible();
    await page.getByTestId("vault-retake").click();
    const dialog = page.getByRole("dialog", { name: "Take Measurements" });
    await expect(dialog).toBeVisible();
    const box = await dialog.boundingBox();
    expect(box!.x).toBeGreaterThanOrEqual(0);
    expect(box!.x + box!.width).toBeLessThanOrEqual(390);
    await page.getByTestId("capture-option-manual-entry").click();
    const manual = page.getByTestId("manual-entry-dialog");
    const manualBox = await manual.boundingBox();
    expect(manualBox!.x + manualBox!.width).toBeLessThanOrEqual(390);
    expect(manualBox!.y + manualBox!.height).toBeLessThanOrEqual(844);
    const overflow = await page.evaluate(
      () => document.documentElement.scrollWidth - window.innerWidth,
    );
    expect(overflow).toBeLessThanOrEqual(0);
  });

  test("744 iPad portrait with touch: the page and its dialogs work", async ({
    browser,
  }) => {
    const context = await browser.newContext({
      viewport: { width: 744, height: 1133 },
      hasTouch: true,
      isMobile: true,
      userAgent:
        "Mozilla/5.0 (iPad; CPU OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
    });
    const page = await context.newPage();
    await signIn(page);
    await openVault(page);
    await page.getByTestId("vault-retake").tap();
    await expect(
      page.getByRole("dialog", { name: "Take Measurements" }),
    ).toBeVisible();
    const overflow = await page.evaluate(
      () => document.documentElement.scrollWidth - window.innerWidth,
    );
    expect(overflow).toBeLessThanOrEqual(0);
    await context.close();
  });
});
