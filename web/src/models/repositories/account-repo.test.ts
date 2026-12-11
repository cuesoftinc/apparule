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

describe("accountRepo language", () => {
  it("PATCHes the language to /me/language and fills the switches the API left out", async () => {
    apiFetch.mockResolvedValue({ ...olderApi, language: "fr" });
    const account = await accountRepo.setLanguage("fr");
    expect(apiFetch).toHaveBeenCalledWith("/v1/me/language", {
      method: "PATCH",
      json: { language: "fr" },
    });
    expect(account.language).toBe("fr");
    expect(account.privacy_prefs.share_links).toBe(false);
  });
});

describe("accountRepo profile photo", () => {
  it.each([["med_1"], [null]])(
    "PATCHes avatar_media_id %s as given",
    async (mediaId) => {
      apiFetch.mockResolvedValue(olderApi);
      await accountRepo.updateMe({ avatar_media_id: mediaId });
      expect(apiFetch).toHaveBeenCalledWith("/v1/me", {
        method: "PATCH",
        json: { avatar_media_id: mediaId },
      });
    },
  );
});
