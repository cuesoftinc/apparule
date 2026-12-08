// /auth/callback lands where sign-in started from: the same-site path the
// Google or Apple button kept, else the dashboard.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, waitFor } from "@testing-library/react";

const replace = vi.fn();
vi.mock("next/navigation", () => ({
  useRouter: () => ({ replace, push: vi.fn() }),
}));
const completeSignIn = vi.fn();
vi.mock("@/auth/AuthContext", () => ({ useAuth: () => ({ completeSignIn }) }));
vi.mock("@/auth/sso", () => ({
  clearSsoClientState: () => true,
  exchangeSsoSelectedChannel: async () => "token",
  readSsoProvider: () => "google",
  selectSsoExchangeChannel: () => ({ channel: "cookie" }),
  startSso: vi.fn(),
}));

import AuthCallbackPage from "./page";

beforeEach(() => {
  replace.mockReset();
  completeSignIn.mockReset();
  completeSignIn.mockResolvedValue({ ok: true });
  window.sessionStorage.clear();
  window.history.replaceState(null, "", "/auth/callback");
});

describe("AuthCallbackPage", () => {
  it("lands on the path the sign-in started for, then forgets it", async () => {
    window.sessionStorage.setItem(
      "apparule_return_to",
      "/dashboard/settings/account/delete",
    );
    render(<AuthCallbackPage />);
    await waitFor(() =>
      expect(replace).toHaveBeenCalledWith(
        "/dashboard/settings/account/delete",
      ),
    );
    expect(window.sessionStorage.getItem("apparule_return_to")).toBeNull();
  });

  it("lands on the dashboard when nothing, or another site, was kept", async () => {
    window.sessionStorage.setItem("apparule_return_to", "//evil.example");
    render(<AuthCallbackPage />);
    await waitFor(() => expect(replace).toHaveBeenCalledWith("/dashboard"));
  });
});
