// The creator pages are designed for the screen they are on [7 Dec 2026]:
// "it's like you didn't take time to really design the platform for each
// screen size". From 900 the picture (the photos, the camera preview, the
// cover) sits beside the fields, top-aligned, and the fields keep a readable
// width (440, 520 from 1280); at 744 to 899 the picture spans the column
// above the fields; under 744 the phone header stands and the page header
// does not. Post an Outfit, Go Live and New Event, as a designer.
import { expect, test, type Page } from "@playwright/test";

const DESIGNER = "tunde.o";
const PAGES = [
  { route: "/dashboard/create", title: "Post an Outfit" },
  { route: "/dashboard/live/go", title: "Go Live" },
  { route: "/dashboard/events/new", title: "New Event" },
] as const;

async function signIn(page: Page) {
  await page.addInitScript((who) => {
    sessionStorage.setItem("apparule.testmode.actor", who);
  }, DESIGNER);
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
}

interface Box {
  left: number;
  right: number;
  top: number;
  bottom: number;
  width: number;
}

/** The two parts of the form: the picture and the fields. */
const parts = (page: Page) =>
  page.evaluate((): { parts: Box[]; column: number } => {
    const form = document.querySelector("[data-page-body] form")!;
    const boxes = [...form.children]
      .filter((el) => el.getAttribute("role") !== "alert")
      .map((el) => el.getBoundingClientRect())
      .filter((r) => r.width > 0 && r.height > 0)
      .map((r) => ({
        left: r.left,
        right: r.right,
        top: r.top,
        bottom: r.bottom,
        width: r.width,
      }));
    const column = document
      .querySelector("[data-page-content]")!
      .getBoundingClientRect().width;
    return { parts: boxes, column };
  });

function sideBySideFaults(
  width: number,
  read: { parts: Box[]; column: number },
): string[] {
  const out: string[] = [];
  if (read.parts.length !== 2)
    return [`the form has ${read.parts.length} parts, expected 2`];
  const [picture, fields] = read.parts as [Box, Box];
  if (width >= 900) {
    if (fields.left < picture.right + 31)
      out.push("the fields do not sit beside the picture");
    if (Math.abs(fields.top - picture.top) > 1)
      out.push(`the fields start ${fields.top - picture.top} px off the top`);
    const readable = width >= 1280 ? 520 : 440;
    if (Math.abs(fields.width - readable) > 1)
      out.push(`the fields are ${fields.width} wide, expected ${readable}`);
    if (Math.abs(fields.right - (picture.left + read.column)) > 1)
      out.push("the fields do not end at the content edge");
  } else {
    if (picture.bottom > fields.top + 1)
      out.push("the picture does not sit above the fields");
    if (Math.abs(picture.width - read.column) > 1)
      out.push(`the picture is ${picture.width} wide, not the column`);
  }
  return out;
}

for (const { route, title } of PAGES) {
  for (const width of [1440, 1280, 1024, 834, 744]) {
    test(`${width} ${route}: the picture and the fields laid out for the width`, async ({
      page,
    }) => {
      await page.setViewportSize({ width, height: 900 });
      await signIn(page);
      await page.goto(route);
      await expect(
        page.locator("[data-page-header] h1", { hasText: title }),
      ).toBeVisible();
      await expect(page.locator("[data-page-body] form")).toBeVisible();
      await page.waitForTimeout(300);
      expect(sideBySideFaults(width, await parts(page))).toEqual([]);
    });
  }

  test(`393 ${route}: the phone header stands, the page header does not`, async ({
    page,
  }) => {
    await page.setViewportSize({ width: 393, height: 852 });
    await signIn(page);
    await page.goto(route);
    await expect(
      page
        .locator("header")
        .getByText(title, { exact: true })
        .filter({ visible: true }),
    ).toHaveCount(1);
    await expect(page.locator("[data-page-header]")).toBeHidden();
    const overflow = await page.evaluate(
      () => document.documentElement.scrollWidth - window.innerWidth,
    );
    expect(overflow).toBe(0);
  });
}

test("the check fails a form squeezed into one column at 1440", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await signIn(page);
  await page.goto("/dashboard/live/go");
  await expect(page.locator("[data-page-body] form")).toBeVisible();
  await page.addStyleTag({
    content: "[data-page-body] form{display:block!important}",
  });
  await page.waitForTimeout(200);
  const found = sideBySideFaults(1440, await parts(page)).join("\n");
  expect(found).toContain("do not sit beside the picture");
});
