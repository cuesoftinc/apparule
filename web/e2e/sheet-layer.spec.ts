// An open dialog dims the whole app, the rail included, and sits in the
// middle of its scrim (7 Dec 2026: the rail stayed bright above the Report,
// Block and Post Options scrims, so it looked usable behind a modal). This
// fails when the rail's centre is still the rail with a dialog open, or
// when the dialog drifts off the centre of the room beside the rail (8 Dec
// 2026, src/design/dialog-centre.test.ts: dialogs centre in the dimmed room
// beside the rail, the window's centre plus the rail's half width).
import { expect, test, type Page } from "@playwright/test";

async function signIn(page: Page) {
  await page.goto("/signin");
  await page.getByRole("button", { name: /continue with google/i }).click();
  await page.waitForURL("**/dashboard");
  await page.getByTestId("post-card").first().waitFor();
}

const measure = (page: Page, name: string | RegExp) =>
  page.getByRole("dialog", { name }).evaluate((dialog) => {
    const nav = document.querySelector("nav[data-expanded]")!;
    const n = nav.getBoundingClientRect();
    // a modal turns pointer events off under it; hit-test by paint order
    const probe = document.createElement("style");
    probe.textContent = "* { pointer-events: auto !important; }";
    document.head.append(probe);
    const hit = document.elementFromPoint(
      n.left + n.width / 2,
      n.top + n.height / 2,
    );
    probe.remove();
    const r = dialog.getBoundingClientRect();
    const half = parseFloat(
      getComputedStyle(document.documentElement).getPropertyValue(
        "--rail-half",
      ),
    );
    return {
      railWidth: n.width,
      railHit: hit ? nav.contains(hit) : true,
      dx: r.left + r.width / 2 - (window.innerWidth / 2 + half),
    };
  });

for (const vp of [
  { width: 1440, height: 900 },
  { width: 1024, height: 768 },
  { width: 744, height: 1133 },
]) {
  test(`Post Options, Report and Block cover the rail at ${vp.width}`, async ({
    page,
  }) => {
    await page.setViewportSize(vp);
    await signIn(page);
    const card = page.getByTestId("post-card").first();
    await card.getByRole("button", { name: "More options" }).click();
    const checks: [string, Awaited<ReturnType<typeof measure>>][] = [];
    await page.getByRole("dialog", { name: "Post Options" }).waitFor();
    checks.push(["Post Options", await measure(page, "Post Options")]);
    await page.getByRole("menuitem", { name: "Report post" }).click();
    const report = page.getByRole("dialog", { name: "Report Post" });
    await report.waitFor();
    checks.push(["Report Post", await measure(page, "Report Post")]);
    await report.getByRole("radio", { name: "Spam or scam" }).click();
    await report.getByRole("button", { name: "Submit Report" }).click();
    await report.getByRole("button", { name: /^Block / }).click();
    const block = /^Block .+\?$/;
    await page.getByRole("dialog", { name: block }).waitFor();
    checks.push(["Block", await measure(page, block)]);
    for (const [name, m] of checks) {
      expect(m.railWidth, `${name}: the rail is drawn`).toBeGreaterThan(0);
      expect(m.railHit, `${name}: the scrim covers the rail`).toBe(false);
      expect(
        Math.abs(m.dx),
        `${name}: centred in the room beside the rail`,
      ).toBeLessThanOrEqual(1);
    }
  });
}
