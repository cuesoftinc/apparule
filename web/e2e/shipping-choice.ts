// A quoted order pays only once its shipping is chosen: the designer has a pickup address and the shopper picks a carrier rate.
import { expect, type APIRequestContext, type Page } from "@playwright/test";

const PICKUP = {
  name: "E2E Studio",
  phone: "+234 803 111 2222",
  line1: "5 Marina",
  city: "Lagos",
  state: "Lagos",
  postal_code: "100001",
  country: "NG",
};

/** The designer's pickup address, through the actor seam. */
export async function addPickup(
  request: APIRequestContext,
  designer: string,
): Promise<void> {
  const res = await request.put("/api/mock/v1/me/ship-from", {
    headers: { "x-mock-actor": designer },
    data: PICKUP,
  });
  expect(res.status()).toBe(200);
}

/** On a quoted order's page: the shopper picks the first carrier rate, which enables Pay. */
export async function chooseShipping(page: Page): Promise<void> {
  const options = page.getByRole("radiogroup", { name: "Shipping options" });
  // a delivery address without its postal code is sent back by the carrier check: complete it
  const problem = page.getByTestId("shipping-address-problem");
  const wrong = await problem.waitFor({ timeout: 6000 }).then(
    () => true,
    () => false,
  );
  if (wrong) {
    await page.getByRole("button", { name: "Edit Address" }).click();
    const dialog = page.getByRole("dialog");
    await dialog.getByLabel("Postal code").fill("100001");
    await dialog.getByRole("button", { name: "Save Address" }).click();
    await expect(dialog).toBeHidden();
  }
  await options.getByRole("radio").first().click();
  await expect(options.getByRole("radio").first()).toHaveAttribute(
    "aria-checked",
    "true",
  );
}
