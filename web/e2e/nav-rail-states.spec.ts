// NavRail state sweep [Specified 2026-12-06, edge moved to 744 on
// 2026-12-07, C84]: the dashboard chrome is ONE rail from 744 up — a 72px
// icon rail at rest that opens to 244px (icons and labels) only while the
// pointer is on it or keyboard focus is inside it, as an overlay: the content
// never moves. Duties:
//
// 1. Phone (<744): no rail at all (the tab bar takes over).
// 2. Tablet 744 to 1263 (touch, the iPad portrait included): the 72px rail;
//    a tap never opens it.
// 3. Desktop ≥1264: rest 72, hover and focus open 244 over the content,
//    leaving closes it, <main> keeps its box in every state; every
//    dashboard route reflows cleanly (no document side-scroll, no element
//    escaping the viewport outside a fitting scroll container).
import { expect, test, type Page } from "@playwright/test";
import { answerPhotoConsent } from "./photo-consent";

const DASHBOARD_ROUTES = [
  "/dashboard",
  "/dashboard/explore",
  "/dashboard/orders",
  "/dashboard/orders/req-apr-1042",
  "/dashboard/vault",
  "/dashboard/create",
  "/dashboard/kiki.adeyemi",
  "/dashboard/amara.designs",
  "/dashboard/settings",
  "/dashboard/settings/notifications",
  "/dashboard/settings/privacy",
  "/dashboard/settings/account",
  "/dashboard/admin/moderation",
  "/dashboard/designer/onboarding",
  "/dashboard/earnings",
];

async function signIn(page: Page) {
  await answerPhotoConsent(page);
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
}

async function settle(page: Page, route: string) {
  await page.goto(route);
  await expect(page.locator("main")).toBeVisible();
  await page.waitForTimeout(400);
}

// Prefix match: the two rails carry distinct landmark labels
// ("Primary" expanded / "Primary, compact" collapsed — landmark rules).
const visibleRail = (page: Page) =>
  page.locator('nav[aria-label^="Primary"]:visible');

const docOverflow = (page: Page) =>
  page.evaluate(
    () =>
      document.documentElement.scrollWidth -
      document.documentElement.clientWidth,
  );

// Every rendered element inside <main> must either fit the viewport
// horizontally or sit inside an overflow-x scroll container that itself
// fits (the mobile-sweep containment rule, applied to the squeezed
// desktop content column).
const contentColumnViolations = (page: Page) =>
  page.evaluate(() => {
    const vw = document.documentElement.clientWidth;
    const violations: string[] = [];
    const fits = (r: DOMRect) => r.right <= vw + 1 && r.left >= -1;
    const scrollContainerOf = (el: Element): Element | null => {
      for (let a = el.parentElement; a; a = a.parentElement) {
        const s = getComputedStyle(a);
        if (s.overflowX === "auto" || s.overflowX === "scroll") return a;
      }
      return null;
    };
    const main = document.querySelector("main");
    if (!main) return ["no <main> landmark"];
    for (const el of main.querySelectorAll("*")) {
      const r = el.getBoundingClientRect();
      if (!r.width || !r.height) continue;
      if (fits(r)) continue;
      const container = scrollContainerOf(el);
      if (!container) {
        violations.push(
          `<${el.tagName.toLowerCase()} class="${el.className
            .toString()
            .slice(0, 60)}"> escapes the viewport without a scroll container`,
        );
      } else if (!fits(container.getBoundingClientRect())) {
        violations.push(
          `<${el.tagName.toLowerCase()}> scroll container itself escapes the viewport`,
        );
      }
      if (violations.length >= 5) break;
    }
    return violations;
  });

for (const width of [390, 743]) {
  test(`phone ${width}: no rail, the floating tab bar takes over — content is never squeezed`, async ({
    page,
  }) => {
    await page.setViewportSize({ width, height: 844 });
    await signIn(page);
    for (const route of [
      "/dashboard",
      "/dashboard/orders",
      "/dashboard/vault",
    ]) {
      await settle(page, route);
      await expect(visibleRail(page), `${route}: no rail`).toHaveCount(0);
      await expect(
        page.getByRole("navigation", { name: "Tabs" }),
        `${route}: tab bar`,
      ).toBeVisible();
      const mainBox = (await page.locator("main").boundingBox())!;
      expect(
        mainBox.width,
        `${route}: content column width`,
      ).toBeGreaterThanOrEqual(width - 2);
      expect(
        await docOverflow(page),
        `${route}: no side-scroll`,
      ).toBeLessThanOrEqual(2);
    }
  });
}

for (const width of [744, 834, 1024]) {
  test(`tablet ${width} (touch): the 72px rail, a tap never opens it`, async ({
    browser,
  }) => {
    const context = await browser.newContext({
      viewport: { width, height: 1024 },
      hasTouch: true,
      isMobile: true,
    });
    const page = await context.newPage();
    await signIn(page);
    for (const route of [
      "/dashboard",
      "/dashboard/orders",
      "/dashboard/vault",
    ]) {
      await settle(page, route);
      const rail = visibleRail(page);
      await expect(rail, `${route}: one visible rail`).toHaveCount(1);
      await expect(rail).toHaveAttribute("data-expanded", "false");
      expect(
        (await rail.boundingBox())!.width,
        `${route}: rest rail width`,
      ).toBeCloseTo(72, 0);
      await expect(page.getByRole("navigation", { name: "Tabs" })).toBeHidden();
      expect(
        await docOverflow(page),
        `${route}: no side-scroll`,
      ).toBeLessThanOrEqual(2);
    }
    await visibleRail(page).getByRole("link", { name: "Home" }).tap();
    await expect(visibleRail(page)).toHaveAttribute("data-expanded", "false");
    await context.close();
  });
}

for (const width of [1264, 1440]) {
  test(`desktop ${width}: rest 72, hover and focus open 244 over the content, <main> never moves`, async ({
    page,
  }) => {
    await page.setViewportSize({ width, height: 900 });
    await signIn(page);
    await settle(page, "/dashboard");
    const rail = visibleRail(page);
    const mainBox = async () => {
      const box = (await page.locator("main").boundingBox())!;
      return { x: box.x, width: box.width };
    };
    const rest = await mainBox();

    await expect(rail).toHaveAttribute("data-expanded", "false");
    expect((await rail.boundingBox())!.width).toBeCloseTo(72, 0);
    expect(rest.x).toBeCloseTo(72, 0);
    await expect(rail.getByText("Reels", { exact: true })).toHaveCount(0);

    await rail.hover();
    await expect(rail).toHaveAttribute("data-expanded", "true");
    await expect(rail.getByText("Reels", { exact: true })).toBeVisible();
    await page.waitForTimeout(300);
    expect((await rail.boundingBox())!.width).toBeCloseTo(244, 0);
    expect(await mainBox(), "hover: <main> keeps its box").toEqual(rest);

    await page.mouse.move(width - 40, 400);
    await expect(rail).toHaveAttribute("data-expanded", "false");
    await page.waitForTimeout(300);
    expect((await rail.boundingBox())!.width).toBeCloseTo(72, 0);

    await page.locator("main").click({ position: { x: 400, y: 5 } });
    await page.keyboard.press("Shift+Tab");
    for (let i = 0; i < 40; i++) {
      if (await rail.evaluate((el) => el.contains(document.activeElement)))
        break;
      await page.keyboard.press("Shift+Tab");
    }
    await expect(rail).toHaveAttribute("data-expanded", "true");
    expect(await mainBox(), "focus: <main> keeps its box").toEqual(rest);
    await page.keyboard.press("Escape");
    await expect(rail).toHaveAttribute("data-expanded", "false");
  });

  test(`desktop ${width}: every dashboard route reflows beside the 72px rail`, async ({
    page,
  }) => {
    await page.setViewportSize({ width, height: 900 });
    await signIn(page);
    for (const route of DASHBOARD_ROUTES) {
      await settle(page, route);
      const rail = visibleRail(page);
      await expect(rail, `${route}: one visible rail`).toHaveCount(1);
      await expect(rail).toHaveAttribute("data-expanded", "false");
      expect(
        (await rail.boundingBox())!.width,
        `${route}: rest rail width`,
      ).toBeCloseTo(72, 0);
      expect(
        await docOverflow(page),
        `${route}: no horizontal document scroll at ${width}`,
      ).toBeLessThanOrEqual(2);
      expect(
        await contentColumnViolations(page),
        `${route}: content containment at ${width}`,
      ).toEqual([]);
    }
  });
}
