// AuthContext restore net — flows/auth.md §2: a failed restore reads as
// signed out (never a stranded aria-busy gate). Providers contract to
// resolve null; this exercises the second net against a rejecting one.
import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { baseAccount } from "@/components/dashboard/settings/settings-test-utils";

const restore = vi.fn();
vi.mock("./test-mode-provider", () => ({
  TestModeAuthProvider: class {
    name = "test-mode" as const;
    restore = (...a: unknown[]) => restore(...a);
    signInWithGoogle = vi.fn();
    signOut = vi.fn();
  },
}));
vi.mock("@/config/env", () => ({ env: { testMode: true } }));

import { AuthProvider, useAuth } from "./AuthContext";

function Probe() {
  const { status } = useAuth();
  return <p data-testid="status">{status}</p>;
}

describe("AuthContext session restore (flows/auth.md §2)", () => {
  it("a rejecting restore reads as signed_out, not a permanent loading gate", async () => {
    restore.mockRejectedValue(new Error("restore exploded"));
    render(
      <AuthProvider>
        <Probe />
      </AuthProvider>,
    );
    await waitFor(() =>
      expect(screen.getByTestId("status")).toHaveTextContent("signed_out"),
    );
  });

  it("a null restore reads as signed_out", async () => {
    restore.mockResolvedValue(null);
    render(
      <AuthProvider>
        <Probe />
      </AuthProvider>,
    );
    await waitFor(() =>
      expect(screen.getByTestId("status")).toHaveTextContent("signed_out"),
    );
  });

  it("a newer copy of the signed-in account replaces it; another account's never does", async () => {
    restore.mockResolvedValue({ account: baseAccount() });
    function Name() {
      const auth = useAuth();
      return (
        <>
          <p data-testid="name">{auth.account?.username ?? "-"}</p>
          <button
            type="button"
            onClick={() =>
              auth.replaceAccount(baseAccount({ username: "kiki.studio" }))
            }
          >
            Mine
          </button>
          <button
            type="button"
            onClick={() =>
              auth.replaceAccount(
                baseAccount({ id: "acc-other", username: "other" }),
              )
            }
          >
            Theirs
          </button>
        </>
      );
    }
    render(
      <AuthProvider>
        <Name />
      </AuthProvider>,
    );
    await waitFor(() =>
      expect(screen.getByTestId("name")).toHaveTextContent("kiki.adeyemi"),
    );
    window.localStorage.setItem(
      "apparule.composer.draft.kiki.adeyemi",
      '{"caption":"Unsent look"}',
    );
    fireEvent.click(screen.getByRole("button", { name: "Mine" }));
    expect(screen.getByTestId("name")).toHaveTextContent("kiki.studio");
    // The unsent composer draft follows the rename.
    expect(
      window.localStorage.getItem("apparule.composer.draft.kiki.studio"),
    ).toBe('{"caption":"Unsent look"}');
    expect(
      window.localStorage.getItem("apparule.composer.draft.kiki.adeyemi"),
    ).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "Theirs" }));
    expect(screen.getByTestId("name")).toHaveTextContent("kiki.studio");
  });
});
