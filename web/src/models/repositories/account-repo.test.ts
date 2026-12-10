// An API that leaves a switch out (an older build, the phone's set only)
// never hands the panes an undefined switch.
import { beforeEach, describe, expect, it, vi } from "vitest";

const apiFetch = vi.fn();
vi.mock("@/lib/api", () => ({
  apiFetch: (...a: unknown[]) => apiFetch(...a),
}));

import { accountRepo } from "./account-repo";

const olderApi = {
  id: "acc-kiki",
  username: "kiki.adeyemi",
  notification_prefs: {
    quotes: true,
    order_status: false,
    social: true,
    payouts: true,
  },
};

beforeEach(() => {
  apiFetch.mockReset();
});

describe("accountRepo", () => {
  it.each([
    ["me", () => accountRepo.me()],
    ["updateMe", () => accountRepo.updateMe({ display_name: "Kiki" })],
    ["requestDeletion", () => accountRepo.requestDeletion()],
  ])(
    "%s fills the switches the API left out with its defaults",
    async (_, call) => {
      apiFetch.mockResolvedValue(olderApi);
      const account = await call();
      expect(account.privacy_prefs).toEqual({
        ai_processing: true,
        nearby_recommendations: true,
        model_training: false,
        share_links: false,
      });
      expect(account.notification_prefs.likes).toBe(true);
      expect(account.notification_prefs.ads_and_offers).toBe(false);
      expect(account.notification_prefs.order_status).toBe(false);
    },
  );
});
