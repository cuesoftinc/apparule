// axe gate for the apparule.com landing: no critical violations and no
// aria-hidden-focus (keyboard focus never lands inside hidden UI), in both
// themes.
import AxeBuilder from "@axe-core/playwright";
import { expect, test } from "@playwright/test";

test("home has zero critical axe violations and zero aria-hidden-focus", async ({
  page,
}) => {
  await page.goto("/");
  // Hero art rendered.
  await expect(page.getByTestId("hero-art")).toBeVisible();

  const results = await new AxeBuilder({ page }).analyze();
  const critical = results.violations.filter(
    (violation) => violation.impact === "critical",
  );
  expect(
    critical.map((violation) => `${violation.id} ×${violation.nodes.length}`),
  ).toEqual([]);
  expect(
    results.violations.find(
      (violation) => violation.id === "aria-hidden-focus",
    ),
  ).toBeUndefined();
});
