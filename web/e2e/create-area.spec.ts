// Web area 8 journeys: the Create menu, the Post an Outfit composer, and the
// story and Reel creators, in TEST_MODE against the in-app mock server.
// Serial: the mock store is a module singleton. A canvas stands in for the
// camera, so recording runs the real MediaRecorder.
import { expect, test, type Page } from "@playwright/test";
import { holdMockStore } from "./store-lock";

holdMockStore();
test.describe.configure({ mode: "serial" });
test.use({ viewport: { width: 1440, height: 900 } });

test.beforeAll(async ({ request }) => {
  const res = await request.post("/api/mock/v1/testing/reset");
  if (!res.ok()) throw new Error("mock store reset failed");
});

const TINY_JPEG = Buffer.from(
  "/9j/4AAQSkZJRgABAQEAYABgAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/wAALCAABAAEBAREA/8QAFAABAAAAAAAAAAAAAAAAAAAACf/EABQQAQAAAAAAAAAAAAAAAAAAAAD/2gAIAQEAAD8AVN//2Q==",
  "base64",
);
const DESIGNER = "tunde.o";

const FAKE_CAMERA = `
navigator.mediaDevices.getUserMedia = async () => {
  const canvas = document.createElement("canvas");
  canvas.width = 360; canvas.height = 640;
  const ctx = canvas.getContext("2d");
  let n = 0;
  setInterval(() => { ctx.fillStyle = "hsl(" + (n++ % 360) + ",40%,60%)"; ctx.fillRect(0, 0, 360, 640); }, 100);
  return canvas.captureStream(15);
};`;

async function signIn(page: Page, actor?: string, camera = FAKE_CAMERA) {
  await page.addInitScript(
    ([who]) => {
      if (who) sessionStorage.setItem("apparule.testmode.actor", who);
    },
    [actor ?? ""],
  );
  await page.addInitScript(camera);
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
}

async function openCreate(page: Page, item: "Story" | "Look" | "Reel") {
  await page
    .getByRole("button", { name: "Create" })
    .filter({ visible: true })
    .first()
    .click();
  await page.getByRole("menuitem", { name: item }).click();
}

// The posting dialog is on screen only while the post is on its way, and the
// mock answers at once: each write is held a moment so the dialog can be seen
// on a machine of any speed.
async function holdWrites(page: Page) {
  await page.route("**/api/mock/v1/**", async (route) => {
    if (route.request().method() === "POST") {
      await new Promise((resolve) => setTimeout(resolve, 500));
    }
    await route.continue();
  });
}

// The camera opens on a press of Turn On Camera, which asks the browser.
async function cameraReady(page: Page) {
  await page.getByRole("button", { name: "Turn On Camera" }).click();
  await expect(page.getByTestId("creator-capture")).toHaveAttribute(
    "data-state-name",
    "ready",
  );
}

test("the designer's Create menu lists Story, Look, Reel, Sketch to 3D, Host an Event and Go Live; Look opens the composer", async ({
  page,
}) => {
  await signIn(page, DESIGNER);
  await page
    .getByRole("button", { name: "Create" })
    .filter({ visible: true })
    .first()
    .click();
  await expect(
    page.getByRole("menu", { name: "Create" }).getByRole("menuitem"),
  ).toHaveText([
    "Story",
    "Look",
    "Reel",
    "Sketch to 3D",
    "Host an Event",
    "Go Live",
  ]);
  await page.getByRole("menuitem", { name: "Look" }).click();
  await page.waitForURL("**/dashboard/create");
  await expect(
    page.getByRole("heading", { name: "Post an Outfit" }),
  ).toBeVisible();
});

test("Post an Outfit: keyboard reorder, a refused photo, then publish", async ({
  page,
}) => {
  await signIn(page, DESIGNER);
  await page.goto("/dashboard/create");
  await expect(page.getByTestId("composer-dropzone")).toBeVisible();
  await expect(page.getByTestId("composer-publish")).toBeDisabled();

  await page.getByTestId("media-input").setInputFiles([
    { name: "a.jpg", mimeType: "image/jpeg", buffer: TINY_JPEG },
    { name: "b.jpg", mimeType: "image/jpeg", buffer: TINY_JPEG },
  ]);
  await expect(page.getByTestId("composer-tile")).toHaveCount(2);
  await page
    .getByRole("button", { name: /Photo 1: press Alt/ })
    .press("Alt+ArrowRight");
  await expect(page.getByRole("status")).toHaveText(
    "Photo moved to position 2",
  );

  await page.getByLabel("Caption").fill("Indigo adire gown, cut to measure.");
  await page.getByRole("button", { name: "Adire", exact: true }).click();
  await expect(
    page.getByRole("button", { name: "Remove Adire" }),
  ).toBeVisible();
  await page.getByRole("button", { name: "Men", exact: true }).click();
  await expect(
    page.getByRole("button", { name: "Men", exact: true }),
  ).toHaveAttribute("aria-pressed", "true");
  await page.getByLabel("Base Price").fill("85,000");
  await page.getByLabel("Turnaround").fill("21");
  await page.getByRole("switch", { name: "Quote on Request" }).click();
  await expect(page.getByLabel("Base Price")).toBeDisabled();
  await page.getByRole("switch", { name: "Quote on Request" }).click();

  // Save Draft keeps the form across a reload.
  await page.getByRole("button", { name: "Save Draft" }).click();
  await expect(page.getByText("Draft saved")).toBeVisible();
  await page.reload();
  await expect(page.getByLabel("Caption")).toHaveValue(
    "Indigo adire gown, cut to measure.",
  );

  // The upload gate refuses an unsure photo: Not Accepted, with a review.
  await page.getByTestId("media-input").setInputFiles({
    name: "unsure.jpg",
    mimeType: "image/jpeg",
    buffer: TINY_JPEG,
  });
  await page.getByTestId("composer-publish").click();
  const refused = page.getByTestId("not-accepted-dialog");
  await expect(refused).toBeVisible();
  await expect(refused.getByText("This post was not accepted")).toBeVisible();
  await refused.getByRole("button", { name: "Ask for Review" }).click();
  await expect(refused.getByText(/Sent for review/)).toBeVisible();
  await refused.getByRole("button", { name: "Replace Photo" }).click();
  await expect(page.getByTestId("composer-tile")).toHaveCount(0);

  await page.getByTestId("media-input").setInputFiles({
    name: "ok.jpg",
    mimeType: "image/jpeg",
    buffer: TINY_JPEG,
  });
  await page.getByTestId("composer-publish").click();
  await expect(page.getByText("Outfit published")).toBeVisible();
  await page.waitForURL(/\/p\/[^/]+$/);
});

test("Post an Outfit: a photo that fails to go up says so, holds Publish, and Retry recovers", async ({
  page,
}) => {
  await signIn(page, DESIGNER);
  await page.goto("/dashboard/create");
  // An enveloped 500 (internal): a bare 500 is Cloud Run still starting the
  // safety check, which the upload waits out for up to four minutes.
  await page.route("**/api/mock/v1/media", (route) =>
    route.fulfill({
      status: 500,
      contentType: "application/json",
      body: JSON.stringify({
        error: { code: "internal", message: "Something went wrong" },
      }),
    }),
  );
  await page.getByTestId("media-input").setInputFiles({
    name: "a.jpg",
    mimeType: "image/jpeg",
    buffer: TINY_JPEG,
  });
  await page.getByLabel("Caption").fill("Gown");
  await page.getByLabel("Turnaround").fill("7");
  await expect(page.getByTestId("early-upload-failed")).toBeVisible();
  await expect(page.getByTestId("composer-publish")).toBeDisabled();
  await page.unroute("**/api/mock/v1/media");
  await page.getByTestId("early-upload-retry").click();
  await expect(page.getByTestId("composer-publish")).toBeEnabled();
  await expect(page.getByLabel("Caption")).toHaveValue("Gown");
});

test("a buyer sees the Become a Designer upsell on the composer", async ({
  page,
}) => {
  await signIn(page);
  await page.goto("/dashboard/create");
  await expect(page.getByTestId("become-designer")).toBeVisible();
});

test("Story creator: capture, edit, post, and the live toast", async ({
  page,
}) => {
  await signIn(page, DESIGNER);
  await openCreate(page, "Story");
  await cameraReady(page);
  await expect(page.getByTestId("creator-hint")).toContainText("up to 15 s");

  await page.getByTestId("creator-gallery-input").setInputFiles({
    name: "story.jpg",
    mimeType: "image/jpeg",
    buffer: TINY_JPEG,
  });
  await expect(page.getByTestId("story-card")).toHaveAttribute("data-loaded");
  await page.getByRole("button", { name: "Add text" }).click();
  const text = page.getByLabel("Text on your story");
  await expect(text).toHaveAttribute("maxlength", "80");
  await text.fill("New grey agbada, ready in five days.");
  await page.keyboard.press("Enter");

  await holdWrites(page);
  await page.getByTestId("story-post").click();
  await expect(page.getByTestId("posting-dialog")).toBeVisible();
  await expect(page.getByText("Your story is live")).toBeVisible();
  await expect(page.getByTestId("creator-edit")).toBeHidden();
});

const CAMERA_BLOCKED = `navigator.mediaDevices.getUserMedia = () => Promise.reject(new DOMException("no", "NotAllowedError"));`;

test("Story creator: a blocked camera explains the lock icon and offers an upload", async ({
  page,
}) => {
  await signIn(page, DESIGNER, CAMERA_BLOCKED);
  await openCreate(page, "Story");
  await page.getByRole("button", { name: "Turn On Camera" }).click();
  await expect(page.getByText("Camera access is blocked")).toBeVisible();
  await expect(page.getByText(/lock icon in the address bar/)).toBeVisible();
  await expect(page.getByRole("button", { name: "Open Settings" })).toHaveCount(
    0,
  );
  await expect(
    page.getByRole("button", { name: "Upload From Your Device" }),
  ).toBeVisible();
  await page.getByRole("button", { name: "Close" }).click();
  await expect(page.getByTestId("creator-dialog")).toBeHidden();
});

test("Story creator: with no camera a story is made from an upload and appears in the tray", async ({
  page,
}) => {
  await signIn(page, undefined, CAMERA_BLOCKED);
  const tray = page.getByRole("region", { name: "Stories" });
  await expect(
    tray.getByRole("button", { name: "Add to your story" }),
  ).toBeVisible();
  await openCreate(page, "Story");
  await page.getByTestId("creator-gallery-input").setInputFiles({
    name: "story.jpg",
    mimeType: "image/jpeg",
    buffer: TINY_JPEG,
  });
  await expect(page.getByTestId("story-card")).toHaveAttribute("data-loaded");
  await page.getByTestId("story-post").click();
  await expect(page.getByText("Your story is live")).toBeVisible();
  await expect(tray.getByRole("button", { name: "Your story" })).toBeVisible();
});

test("Story creator: a camera that fails offers Try Again", async ({
  page,
}) => {
  await signIn(
    page,
    DESIGNER,
    `navigator.mediaDevices.getUserMedia = () => Promise.reject(new DOMException("busy", "NotReadableError"));`,
  );
  await openCreate(page, "Story");
  await page.getByRole("button", { name: "Turn On Camera" }).click();
  await expect(page.getByText("Couldn’t open the camera")).toBeVisible();
  await expect(page.getByRole("button", { name: "Try Again" })).toBeVisible();
});

test("Story creator: a refused photo opens Not Accepted and Choose Another goes back to capture", async ({
  page,
}) => {
  await signIn(page, DESIGNER);
  await openCreate(page, "Story");
  await cameraReady(page);
  await page.getByTestId("creator-gallery-input").setInputFiles({
    name: "unsure.jpg",
    mimeType: "image/jpeg",
    buffer: TINY_JPEG,
  });
  await expect(page.getByTestId("story-card")).toHaveAttribute("data-loaded");
  await page.getByTestId("story-post").click();
  const refused = page.getByTestId("posting-dialog");
  await expect(refused.getByText("This story was not accepted")).toBeVisible();
  await refused.getByRole("button", { name: "Choose Another" }).click();
  await expect(page.getByTestId("creator-capture")).toBeVisible();
});

test("Reel creator: record, trim and caption, then post", async ({ page }) => {
  await signIn(page, DESIGNER);
  await openCreate(page, "Reel");
  await cameraReady(page);
  await expect(page.getByTestId("creator-hint")).toContainText("up to 90 s");

  const shutter = page.getByTestId("creator-shutter");
  const box = (await shutter.boundingBox())!;
  await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
  await page.mouse.down();
  await page.waitForTimeout(3600);
  await page.mouse.up();

  const details = page.getByTestId("reel-details");
  await expect(details).toBeVisible();
  await expect(page.getByTestId("trim-bar")).toBeVisible();
  await expect(page.getByTestId("cover-picker")).toBeVisible();
  await expect(page.getByRole("slider", { name: "Trim end" })).toBeVisible();
  await details.getByLabel("Caption").fill("Walking the Ankara look.");
  await expect(details.getByText("24 of 300 characters")).toBeVisible();

  await holdWrites(page);
  await page.getByTestId("reel-post").click();
  await expect(page.getByTestId("posting-dialog")).toBeVisible();
  await expect(page.getByText("Your Reel is live")).toBeVisible();
});

test("Reel creator: a clip shorter than 3 seconds is turned away", async ({
  page,
}) => {
  await signIn(page, DESIGNER);
  await openCreate(page, "Reel");
  await cameraReady(page);
  const box = (await page.getByTestId("creator-shutter").boundingBox())!;
  await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
  await page.mouse.down();
  await page.waitForTimeout(1200);
  await page.mouse.up();
  await expect(page.getByText("Hold for at least 3 seconds")).toBeVisible();
  await expect(page.getByTestId("reel-details")).toBeHidden();
});

test("the story creator closes with Escape", async ({ page }) => {
  await signIn(page, DESIGNER);
  await openCreate(page, "Story");
  await cameraReady(page);
  await page.keyboard.press("Escape");
  await expect(page.getByTestId("creator-capture")).toBeHidden();
});
