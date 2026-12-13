// Shared by the notification specs: the seeded buyer's own list has no
// follow row, so a spec that needs Follow Back adds one to GET /notifications.
import type { Page } from "@playwright/test";

/** A follow row for the seeded buyer, whose own list has none. */
export async function withFollowRow(page: Page) {
  await page.route("**/api/mock/v1/notifications", async (route) => {
    if (route.request().method() !== "GET") return route.continue();
    const res = await route.fetch();
    const json = await res.json();
    json.items = [
      {
        id: "ntf-follow-e2e",
        account_id: "acc-kiki",
        kind: "follow",
        payload_ref: "funmi.b",
        text: "funmi.b started following you",
        actor: { username: "funmi.b", avatar_url: null },
        thumb_url: null,
        read_at: null,
        created_at: new Date().toISOString(),
      },
      ...json.items,
    ];
    return route.fulfill({ response: res, json });
  });
}
