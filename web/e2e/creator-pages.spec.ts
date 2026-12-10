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

// The Go Live preview is one 9:16 tile that never grows past 280 px; the other pictures span the column.
const PICTURE_CAP: Record<string, number> = { "/dashboard/live/go": 280 };

function sideBySideFaults(
  width: number,
  read: { parts: Box[]; column: number },
  route: string,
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
    const want = Math.min(read.column, PICTURE_CAP[route] ?? read.column);
    if (Math.abs(picture.width - want) > 1)
      out.push(`the picture is ${picture.width} wide, not ${want}`);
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
      expect(sideBySideFaults(width, await parts(page), route)).toEqual([]);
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
  const found = sideBySideFaults(
    1440,
    await parts(page),
    "/dashboard/live/go",
  ).join("\n");
  expect(found).toContain("do not sit beside the picture");
});

// Post an Outfit with photos added (7 Dec 2026 review: the photos column was
// 632 x 752 at 1440 with 134 x 179 thumbnails in its top-left corner): from
// 744 the cover fills the drop target's room and the grid of photos spans
// the column, 4 across, 5 from 1280. Real photos, so the tiles can be seen.
const PHOTOS = [
  "public/landing/look-kaftan.w960.webp",
  "public/landing/look-ankara-suit.w960.webp",
  "public/landing/market-iro-buba.w960.webp",
  "public/landing/gele-portrait.w960.webp",
  "public/landing/look-red-carpet.w960.webp",
];

interface PhotoReading {
  column: Box;
  fields: Box;
  stage: Box | null;
  grid: Box;
  firstRow: Box[];
  paintedBottom: number;
  /** The Cover pill and the cover photo's painted box inside the stage. */
  pill: Box | null;
  photo: Box | null;
}

const readPhotos = (page: Page) =>
  page.evaluate((): PhotoReading => {
    const box = (el: Element) => {
      const r = el.getBoundingClientRect();
      return {
        left: r.left,
        right: r.right,
        top: r.top,
        bottom: r.bottom,
        width: r.width,
      };
    };
    const form = document.querySelector("[data-page-body] form")!;
    const [column, fields] = [...form.children].filter(
      (el) => el.getAttribute("role") !== "alert",
    );
    const stage = column!.querySelector('[data-testid="composer-stage"]');
    const grid = column!.querySelector('[data-testid="composer-tiles"]')!;
    const tiles = [...grid.children].map(box);
    const top = Math.min(...tiles.map((t) => t.top));
    let paintedBottom = 0;
    for (const el of column!.querySelectorAll("img, p, li")) {
      const r = el.getBoundingClientRect();
      if (r.width > 0 && r.height > 0)
        paintedBottom = Math.max(paintedBottom, r.bottom);
    }
    const pill = stage?.querySelector("figcaption");
    const img = stage?.querySelector("img") as HTMLImageElement | null;
    let photo = null;
    if (img && img.naturalWidth > 0 && stage!.getBoundingClientRect().width) {
      const s = img.getBoundingClientRect();
      const scale = Math.min(
        s.width / img.naturalWidth,
        s.height / img.naturalHeight,
      );
      const w = img.naturalWidth * scale;
      const h = img.naturalHeight * scale;
      const left = s.left + (s.width - w) / 2;
      const top = s.top + (s.height - h) / 2;
      photo = { left, right: left + w, top, bottom: top + h, width: w };
    }
    return {
      pill: pill && pill.getBoundingClientRect().width > 0 ? box(pill) : null,
      photo,
      column: box(column!),
      fields: box(fields!),
      stage:
        stage && stage.getBoundingClientRect().width > 0 ? box(stage) : null,
      grid: box(grid),
      firstRow: tiles.filter((t) => Math.abs(t.top - top) < 1),
      paintedBottom,
    };
  });

function photoFaults(width: number, r: PhotoReading): string[] {
  const out: string[] = [];
  if (!r.stage) out.push("no cover at the drop target's size");
  else if (Math.abs(r.stage.width - r.column.width) > 1)
    out.push(
      `the cover is ${r.stage.width} wide in a ${r.column.width} column`,
    );
  // the Cover pill sits on the photo, not on the stage's empty band
  if (r.pill && r.photo) {
    if (
      r.pill.left < r.photo.left - 0.5 ||
      r.pill.bottom > r.photo.bottom + 0.5
    )
      out.push(
        `the Cover pill sits off the photo (pill ${Math.round(r.pill.left)},${Math.round(r.pill.bottom)}; photo ${Math.round(r.photo.left)},${Math.round(r.photo.bottom)})`,
      );
  } else if (r.stage) out.push("the cover stage has no Cover pill on a photo");
  const across = width >= 1280 ? 5 : 4;
  if (r.firstRow.length !== across)
    out.push(`${r.firstRow.length} photos across, expected ${across}`);
  const last = r.firstRow[r.firstRow.length - 1];
  if (last && Math.abs(last.right - r.column.right) > 1)
    out.push(
      `the grid ends ${Math.round(r.column.right - last.right)} px short of the column`,
    );
  if (width >= 900) {
    const empty = r.fields.bottom - r.paintedBottom;
    const height = r.fields.bottom - r.fields.top;
    if (empty > height * 0.4)
      out.push(`the photos leave ${Math.round(empty)} px of the column empty`);
  }
  return out;
}

async function addPhotos(page: Page) {
  await page.getByTestId("media-input").setInputFiles(PHOTOS);
  await expect(page.getByTestId("composer-tile")).toHaveCount(PHOTOS.length);
  await page.waitForFunction(() =>
    [...document.querySelectorAll('[data-testid="composer-tile"] img')].every(
      (img) => (img as HTMLImageElement).complete,
    ),
  );
}

for (const width of [1440, 1280, 1024, 834, 744]) {
  test(`${width} Post an Outfit with photos: the cover and the grid fill the picture column`, async ({
    page,
  }) => {
    await page.setViewportSize({ width, height: 900 });
    await signIn(page);
    await page.goto("/dashboard/create");
    await addPhotos(page);
    expect(photoFaults(width, await readPhotos(page))).toEqual([]);
  });
}

test("the photo check fails the phone strip in a wide column", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await signIn(page);
  await page.goto("/dashboard/create");
  await addPhotos(page);
  // the strip of 134 px thumbnails, as before 7 Dec
  await page.addStyleTag({
    content:
      '[data-testid="composer-stage"]{display:none!important}[data-testid="composer-tiles"]{grid-template-columns:repeat(auto-fill,134px)!important}',
  });
  await page.waitForTimeout(200);
  const found = photoFaults(1440, await readPhotos(page)).join("\n");
  expect(found).toContain("no cover");
  expect(found).toContain("short of the column");
  expect(found).toContain("of the column empty");
});

// The fields column is one edge (7 Dec 2026 review: Style Tags and the
// toggle rows sat 16 px in, a helper 4 px in, Style Tags in a bigger, bolder
// face than the other labels): every label, helper and toggle row starts on
// the column's edge (a second column of a pair, like Time, starts on its
// own), and every label is set in one face.
const readEdges = (page: Page) =>
  page.evaluate(() => {
    const form = document.querySelector("[data-page-body] form")!;
    const fields = [...form.children]
      .filter((el) => el.getAttribute("role") !== "alert")
      .filter((el) => el.getBoundingClientRect().width > 0)
      .pop()!;
    const edge = fields.getBoundingClientRect().left;
    const inset: string[] = [];
    const starts = [
      ...fields.querySelectorAll(
        "label, [data-field-label], p, [data-toggle-row] > :first-child",
      ),
    ].filter(
      (el) =>
        el.getBoundingClientRect().width > 0 &&
        !el.closest(".sr-only") &&
        !el.classList.contains("sr-only"),
    );
    for (const el of starts) {
      const off = el.getBoundingClientRect().left - edge;
      if (off > 1.5 && off <= 24)
        inset.push(
          `"${(el.textContent ?? "").trim().slice(0, 24)}" ${off} px in`,
        );
    }
    const faces = new Set(
      [...fields.querySelectorAll("label, [data-field-label]")]
        .filter((el) => el.getBoundingClientRect().width > 0)
        .map((el) => {
          const s = getComputedStyle(el);
          return `${s.fontSize} ${s.fontWeight}`;
        }),
    );
    return { inset, faces: [...faces], read: starts.length };
  });

for (const { route, title } of PAGES) {
  for (const width of [1440, 1024, 744, 393]) {
    test(`${width} ${route}: the fields column keeps one edge and one label face`, async ({
      page,
    }) => {
      await page.setViewportSize({ width, height: 900 });
      await signIn(page);
      await page.goto(route);
      await expect(page.locator("[data-page-body] form")).toBeVisible();
      await expect(page.getByText(title).first()).toBeAttached();
      const edges = await readEdges(page);
      expect(edges.read).toBeGreaterThan(3);
      expect(edges.inset).toEqual([]);
      expect(edges.faces).toHaveLength(1);
    });
  }
}

test("the edge check fails a toggle row set in by 16 px", async ({ page }) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await signIn(page);
  await page.goto("/dashboard/live/go");
  await expect(page.locator("[data-page-body] form")).toBeVisible();
  await page.addStyleTag({
    content: "[data-toggle-row]{padding-left:16px!important}",
  });
  const edges = await readEdges(page);
  expect(edges.inset.join("\n")).toContain("16 px in");
});

// A saving form keeps its shape: Go Live's Starting and New Event's Saving
// skeletons draw each row where the loaded row sits, at its height.
type Rows = Record<string, { top: number; height: number }>;
const readRows = (page: Page, root: string) =>
  page.evaluate((sel): Rows => {
    const body = document.querySelector("[data-page-body]")!;
    const top = body.getBoundingClientRect().top;
    const out: Rows = {};
    const scope = document.querySelector(sel)!;
    for (const el of [
      ...scope.querySelectorAll<HTMLElement>("[data-form-row]"),
    ]) {
      const r = el.getBoundingClientRect();
      out[el.dataset.formRow!] = { top: r.top - top, height: r.height };
    }
    return out;
  }, root);

function rowFaults(loaded: Rows, skeleton: Rows): string[] {
  const out: string[] = [];
  if (Object.keys(loaded).length < 5)
    return [`only ${Object.keys(loaded).length} form rows read`];
  for (const [key, row] of Object.entries(loaded)) {
    const s = skeleton[key];
    if (!s) {
      out.push(`the skeleton has no ${key} row`);
      continue;
    }
    if (Math.abs(s.top - row.top) > 2)
      out.push(`the ${key} row starts ${Math.round(s.top - row.top)} px off`);
    if (Math.abs(s.height - row.height) > 2)
      out.push(
        `the ${key} row is ${Math.round(s.height - row.height)} px off in height`,
      );
  }
  return out;
}

const SAVING = [
  {
    route: "/dashboard/live/go",
    field: "Title",
    value: "Indigo fittings",
    submit: "Go Live",
    api: "**/api/mock/v1/live",
    skeleton: '[data-testid="go-live-skeleton"]',
  },
  {
    route: "/dashboard/events/new",
    field: "Event Name",
    value: "Adire evening",
    submit: "Publish Event",
    api: "**/api/mock/v1/events",
    skeleton: '[data-testid="event-form-skeleton"]',
  },
] as const;

for (const flow of SAVING) {
  for (const width of [1440, 1024, 834, 393]) {
    test(`${width} ${flow.route}: the saving skeleton mirrors the form row for row`, async ({
      page,
    }) => {
      await page.setViewportSize({ width, height: 900 });
      await signIn(page);
      await page.goto(flow.route);
      await page.getByLabel(flow.field, { exact: true }).fill(flow.value);
      const loaded = await readRows(page, "[data-page-body] form");
      await page.route(flow.api, (route) =>
        route.request().method() === "POST"
          ? new Promise(() => {})
          : route.fallback(),
      );
      await page.getByRole("button", { name: flow.submit }).click();
      await expect(page.locator(flow.skeleton)).toBeVisible();
      const skeleton = await readRows(page, flow.skeleton);
      expect(rowFaults(loaded, skeleton)).toEqual([]);
    });
  }
}

test("the skeleton check fails a skeleton missing a row", async ({ page }) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await signIn(page);
  await page.goto("/dashboard/live/go");
  await page.getByLabel("Title", { exact: true }).fill("Fittings");
  const loaded = await readRows(page, "[data-page-body] form");
  await page.route("**/api/mock/v1/live", (route) =>
    route.request().method() === "POST"
      ? new Promise(() => {})
      : route.fallback(),
  );
  await page.getByRole("button", { name: "Go Live" }).click();
  await expect(page.getByTestId("go-live-skeleton")).toBeVisible();
  // the two pill bars of 7 Dec: no Pinned Look, no toggle row
  await page.addStyleTag({
    content:
      '[data-testid="go-live-skeleton"] [data-form-row="look"],[data-testid="go-live-skeleton"] [data-form-row="comments"]{display:none!important}',
  });
  const found = rowFaults(
    loaded,
    await readRows(page, '[data-testid="go-live-skeleton"]'),
  ).join("\n");
  expect(found).toContain("submit row starts");
});

// Go Live is a Create destination: the designer's Create menu opens it, as
// the app's Create sheet does, and from 744 it has no back arrow.
test("Create, then Go Live, opens the Go Live page with no back arrow", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1280, height: 900 });
  await signIn(page);
  await page
    .getByRole("button", { name: "Create" })
    .filter({ visible: true })
    .first()
    .click();
  await page.getByRole("menuitem", { name: "Go Live" }).click();
  await page.waitForURL("**/dashboard/live/go");
  await expect(
    page.locator("[data-page-header] h1", { hasText: "Go Live" }),
  ).toBeVisible();
  await expect(page.locator("[data-page-header] > button")).toHaveCount(0);
});

// Every control on a creator page says it is clickable: the pointer (or
// not-allowed when disabled).
for (const { route } of PAGES) {
  test(`${route}: every control shows the pointer`, async ({ page }) => {
    await page.setViewportSize({ width: 1280, height: 900 });
    await signIn(page);
    await page.goto(route);
    await expect(page.locator("[data-page-body] form")).toBeVisible();
    const wrong = await page.evaluate(() =>
      [
        ...document.querySelectorAll<HTMLElement>(
          '[data-page-body] button, [data-page-body] a[href], [data-page-body] [role="switch"], [data-page-body] [role="button"]',
        ),
      ]
        .filter((el) => el.getBoundingClientRect().width > 0)
        .filter((el) => {
          const c = getComputedStyle(el).cursor;
          const disabled =
            (el as HTMLButtonElement).disabled ||
            el.getAttribute("aria-disabled") === "true";
          return disabled
            ? c !== "not-allowed" && c !== "default"
            : c !== "pointer";
        })
        .map((el) => el.getAttribute("aria-label") ?? el.textContent?.trim()),
    );
    expect(wrong).toEqual([]);
  });
}

// While the signed-in account is still being read, the desktop shell keeps
// its rail and Post an Outfit draws its own loading frame in the content
// area, not a full-window spinner [8 Dec 2026].
test("1440 Post an Outfit loading keeps the rail and its own frame", async ({
  page,
}) => {
  await page.setViewportSize({ width: 1440, height: 900 });
  await signIn(page);
  await page.route(/\/api\/mock\/v1\/me(\?.*)?$/, (route) =>
    route.request().method() === "GET"
      ? new Promise<void>(() => undefined)
      : route.continue(),
  );
  await page.goto("/dashboard/create");
  await expect(page.getByTestId("composer-loading")).toBeVisible();
  await expect(page.locator('nav[aria-label="Primary"]:visible')).toHaveCount(
    1,
  );
  const frame = await page.getByTestId("composer-loading").boundingBox();
  const rail = await page
    .locator('nav[aria-label="Primary"]:visible')
    .boundingBox();
  expect(frame!.x).toBeGreaterThanOrEqual(rail!.x + rail!.width);
});
