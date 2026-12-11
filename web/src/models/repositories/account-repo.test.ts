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

