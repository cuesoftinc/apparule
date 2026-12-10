// The signed-out pages are designed for each width [7 Dec 2026, C84, C87]:
// "it's like you didn't take time to really design the platform for each
// screen size". Sign-in and the sign-in callback share one
// frame (components/auth/AuthFrame.tsx): from 1024 the photograph fills the
// left half edge to edge and the form column is centred on both axes in the
// right half; from 744 the photograph runs across the top and the column
// sits centred under it; under 744 the phone column has 16 px edges and no
// photograph. This fails when a page leaves the frame, when the column is a
// phone column lifted into the middle of a wide window, or when it drifts
// off centre.
import { expect, test, type Page } from "@playwright/test";

const COLUMN = 400;
const VIEWPORTS = [
  { width: 1440, height: 900 },
  { width: 1280, height: 800 },
  { width: 1024, height: 768 },
  { width: 834, height: 1194 },
  { width: 744, height: 1133 },
  { width: 393, height: 852 },
] as const;

interface FramePage {
  name: string;
  open: (page: Page) => Promise<void>;
}

const PAGES: FramePage[] = [
  {
    name: "sign-in",
    open: async (page) => {
      await page.goto("/signin");
      await page
        .getByRole("button", { name: /continue with google/i })
        .waitFor();
    },
  },
  {
    name: "sign-in code step",
    open: async (page) => {
      await page.goto("/signin");
      await page
        .getByLabel("Email or phone number")
        .fill("kiki.adeyemi@example.com");
      await page.getByRole("button", { name: "Continue", exact: true }).click();
      await page.getByLabel("Six-digit code").waitFor();
    },
  },
  {
    name: "callback error",
    open: async (page) => {
      await page.goto("/auth/callback?error=access_denied");
      await page
        .getByRole("heading", { name: "Sign-in was interrupted" })
        .waitFor();
    },
  },
];

const measure = (page: Page) =>
  page.evaluate(() => {
    const box = (sel: string) => {
      const el = document.querySelector(sel);
      if (!el) return null;
      const r = el.getBoundingClientRect();
      const visible = getComputedStyle(el).display !== "none" && r.width > 0;
      return visible ? { x: r.left, y: r.top, w: r.width, h: r.height } : null;
    };
    const column = document.querySelector("[data-auth-column]");
    // the painted block inside the column: its first and last child
    let top = Infinity;
    let bottom = -Infinity;
    for (const child of column ? [...column.children] : []) {
      const r = child.getBoundingClientRect();
      if (r.height < 1) continue;
      top = Math.min(top, r.top);
      bottom = Math.max(bottom, r.bottom);
    }
    return {
      hero: box("[data-auth-hero]"),
      photo: box("[data-auth-hero-image]"),
      pane: box("[data-auth-pane]"),
      column: box("[data-auth-column]"),
      block: Number.isFinite(top) ? { top, bottom } : null,
      overflowX: document.documentElement.scrollWidth - window.innerWidth,
    };
  });

for (const vp of VIEWPORTS) {
  for (const spec of PAGES) {
    test(`${spec.name} at ${vp.width} is laid out for the width`, async ({
      page,
    }) => {
      await page.setViewportSize(vp);
      await spec.open(page);
      await page.waitForTimeout(300);
      const m = await measure(page);
      expect(m.column, "the page is in the auth frame").not.toBeNull();
      expect(m.overflowX).toBeLessThanOrEqual(0);
      const column = m.column!;
      if (vp.width >= 1024) {
        // the photograph is the left half, full height, edge to edge
        expect(m.hero).not.toBeNull();
        expect(Math.abs(m.hero!.x)).toBeLessThanOrEqual(0.5);
        expect(Math.abs(m.hero!.w - vp.width / 2)).toBeLessThanOrEqual(1);
        expect(Math.abs(m.hero!.h - vp.height)).toBeLessThanOrEqual(1);
        // the column is centred in the right half on both axes
        const paneCx = vp.width * 0.75;
        expect(Math.abs(column.w - COLUMN)).toBeLessThanOrEqual(0.5);
        expect(Math.abs(column.x + column.w / 2 - paneCx)).toBeLessThanOrEqual(
          1,
        );
        const blockCy = (m.block!.top + m.block!.bottom) / 2;
        if (m.block!.bottom - m.block!.top < vp.height - 96) {
          expect(Math.abs(blockCy - vp.height / 2)).toBeLessThanOrEqual(2);
        }
      } else if (vp.width >= 744) {
        // the photograph runs across the top; the column is centred under it
        expect(m.hero).not.toBeNull();
        expect(Math.abs(m.hero!.x)).toBeLessThanOrEqual(0.5);
        expect(Math.abs(m.hero!.w - vp.width)).toBeLessThanOrEqual(1);
        // as tall as the width allows while the form fits under it
        expect(m.hero!.h).toBeGreaterThanOrEqual(
          Math.max(
            vp.width * 0.52,
            Math.min(vp.width * 0.79, vp.height - 480),
          ) - 1,
        );
        expect(Math.abs(column.w - COLUMN)).toBeLessThanOrEqual(0.5);
        expect(
          Math.abs(column.x + column.w / 2 - vp.width / 2),
        ).toBeLessThanOrEqual(1);
        expect(m.block!.top).toBeGreaterThanOrEqual(m.hero!.y + m.hero!.h);
      } else {
        // the phone column: no photograph, 16 px edges
        expect(m.hero).toBeNull();
        expect(Math.abs(column.x - 16)).toBeLessThanOrEqual(0.5);
        expect(Math.abs(column.w - (vp.width - 32))).toBeLessThanOrEqual(0.5);
      }
    });
  }
}

// The photograph's head, bun to chin, in its own pixels (960 x 1446).
const HEAD = { left: 515, top: 40, right: 830, bottom: 470 };
const HERO_SHAPES = [
  ...VIEWPORTS.filter((vp) => vp.width >= 744),
  { width: 1024, height: 1366 },
  { width: 1180, height: 820 },
  { width: 900, height: 700 },
];

for (const vp of HERO_SHAPES) {
  test(`the photograph keeps the whole head in frame at ${vp.width} x ${vp.height}`, async ({
    page,
  }) => {
    await page.setViewportSize(vp);
    await PAGES[0].open(page);
    const m = await measure(page);
    const hero = m.hero!;
    const photo = m.photo!;
    // the photograph covers the box
    expect(photo.x).toBeLessThanOrEqual(hero.x + 0.5);
    expect(photo.y).toBeLessThanOrEqual(hero.y + 0.5);
    expect(photo.x + photo.w).toBeGreaterThanOrEqual(hero.x + hero.w - 0.5);
    expect(photo.y + photo.h).toBeGreaterThanOrEqual(hero.y + hero.h - 0.5);
    // the head sits inside it, clear of every edge
    const s = photo.w / 960;
    const head = {
      left: photo.x + HEAD.left * s - hero.x,
      top: photo.y + HEAD.top * s - hero.y,
      right: photo.x + HEAD.right * s - hero.x,
      bottom: photo.y + HEAD.bottom * s - hero.y,
    };
    expect(head.top, "headroom above the bun").toBeGreaterThanOrEqual(12);
    expect(head.left).toBeGreaterThanOrEqual(12);
    expect(hero.w - head.right).toBeGreaterThanOrEqual(12);
    expect(hero.h - head.bottom, "the chin is in frame").toBeGreaterThanOrEqual(
      12,
    );
  });
}

test("Apple comes before Google, as the Welcome masters order them", async ({
  page,
}) => {
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).waitFor();
  const names = await page
    .locator("main")
    .getByRole("button", { name: /continue with (apple|google)/i })
    .allTextContents();
  expect(names.map((n) => n.trim())).toEqual([
    "Continue with Apple",
    "Continue with Google",
  ]);
});
