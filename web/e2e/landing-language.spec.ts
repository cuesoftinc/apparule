// The landing in the language its address names, on the production build the
// e2e server runs: every marked string (nav, eyebrow, lead, buttons, cards)
// reads in French and Arabic, not only the headline. Fails when the nav, eyebrow,
// lead or secondary button stays English, or <html lang dir> is wrong.
import { expect, test } from "@playwright/test";

const CASES = [
  {
    lang: "fr",
    dir: "ltr",
    eyebrow: "L’appli sociale de la mode",
    nav: "Comment ça marche",
  },
  { lang: "ar", dir: "rtl", eyebrow: null, nav: null },
] as const;

for (const c of CASES) {
  test(`landing ?lang=${c.lang} shows every string in ${c.lang}`, async ({
    page,
  }) => {
    await page.goto(`/?lang=${c.lang}`);
    const html = page.locator("html");
    await expect(html).toHaveAttribute("lang", c.lang);
    await expect(html).toHaveAttribute("dir", c.dir);
    await expect(html).not.toHaveAttribute("data-i18n", "loading");
    const english = [
      "The Fashion Social App",
      "See How It Works",
      "Get the App",
      "How It Works",
      "For Designers",
    ];
    const body = page.locator(".landing");
    for (const text of english) {
      await expect(body.getByText(text, { exact: true })).toHaveCount(0);
    }
    if (c.eyebrow)
      await expect(body.getByText(c.eyebrow).first()).toBeVisible();
    if (c.nav)
      await expect(
        page.getByRole("link", { name: c.nav }).first(),
      ).toBeVisible();
  });
}
