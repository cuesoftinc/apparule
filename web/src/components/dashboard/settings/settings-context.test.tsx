// A Settings save reaches the signed-in copy the rail and the profile links
// read, so a rename never leaves them pointing at the old username.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import type { Account } from "@/models";
import { baseAccount } from "./settings-test-utils";

const me = vi.fn();
const updateMe = vi.fn();
vi.mock("@/models/repositories/account-repo", () => ({
  accountRepo: {
    me: (...a: unknown[]) => me(...a),
    consent: () => Promise.resolve([]),
    updateMe: (...a: unknown[]) => updateMe(...a),
  },
}));

const replaceAccount = vi.fn();
let sessionAccount: Account | null = null;
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({ account: sessionAccount, replaceAccount }),
}));

import { SettingsProvider, useSettingsData } from "./settings-context";

function Probe() {
  const settings = useSettingsData();
  return (
    <>
      <p data-testid="shown">
        {settings.account?.username ?? "-"}{" "}
        {settings.account?.designer.enabled ? "designer" : "customer"}
      </p>
      <button
        type="button"
        onClick={() => void settings.updateAccount({ username: "kiki.studio" })}
      >
        Rename
      </button>
    </>
  );
}

beforeEach(() => {
  me.mockReset();
  updateMe.mockReset();
  replaceAccount.mockReset();
  sessionAccount = baseAccount();
  me.mockResolvedValue(baseAccount());
});

describe("SettingsProvider", () => {
  it("hands every saved account to the signed-in session", async () => {
    const renamed = baseAccount({ username: "kiki.studio" });
    updateMe.mockResolvedValue(renamed);
    render(
      <SettingsProvider>
        <Probe />
      </SettingsProvider>,
    );
    await waitFor(() =>
      expect(screen.getByTestId("shown").textContent).toContain("kiki.adeyemi"),
    );
    fireEvent.click(screen.getByRole("button", { name: "Rename" }));
    await waitFor(() => expect(replaceAccount).toHaveBeenCalledWith(renamed));
    expect(screen.getByTestId("shown").textContent).toContain("kiki.studio");
  });

  it("takes a newer signed-in copy, such as designer onboarding reads", async () => {
    const { rerender } = render(
      <SettingsProvider>
        <Probe />
      </SettingsProvider>,
    );
    await waitFor(() =>
      expect(screen.getByTestId("shown").textContent).toContain("customer"),
    );
    sessionAccount = baseAccount({
      designer: { enabled: true, kyc_complete: false },
    });
    rerender(
      <SettingsProvider>
        <Probe />
      </SettingsProvider>,
    );
    await waitFor(() =>
      expect(screen.getByTestId("shown").textContent).toContain("designer"),
    );
  });
});
