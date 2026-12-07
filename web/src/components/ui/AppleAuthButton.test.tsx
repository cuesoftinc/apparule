// AppleAuthButton behavior: TEST_MODE routes to /dashboard on success;
// otherwise the button hands the browser to the Apple flow.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { AppleAuthButton } from "./AppleAuthButton";
import type { SignInResult } from "@/auth/types";

const push = vi.fn();
vi.mock("next/navigation", () => ({ useRouter: () => ({ push }) }));

const signInWithApple = vi.fn<() => Promise<SignInResult>>();
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({ signInWithApple }),
}));

beforeEach(() => {
  push.mockClear();
  signInWithApple.mockReset();
});

describe("AppleAuthButton", () => {
  it("renders the Apple CTA", () => {
    render(<AppleAuthButton />);
    expect(
      screen.getByRole("button", { name: /continue with apple/i }),
    ).toBeInTheDocument();
  });

  it("routes to /dashboard when sign-in succeeds (TEST_MODE)", async () => {
    signInWithApple.mockResolvedValue({
      ok: true,
      session: { account: { username: "kiki.adeyemi" } as never },
    });
    render(<AppleAuthButton />);
    await userEvent.click(screen.getByRole("button"));
    await waitFor(() => expect(push).toHaveBeenCalledWith("/dashboard"));
  });

  it("stays busy through the redirect and does not navigate itself", async () => {
    signInWithApple.mockResolvedValue({
      ok: false,
      code: "redirecting",
      message: "Continuing to Apple…",
    });
    render(<AppleAuthButton />);
    await userEvent.click(screen.getByRole("button"));
    await waitFor(() =>
      expect(screen.getByRole("button")).toHaveAttribute("aria-busy", "true"),
    );
    expect(push).not.toHaveBeenCalled();
  });

  it("shows the notice when Apple sign-in is unavailable", async () => {
    signInWithApple.mockResolvedValue({
      ok: false,
      code: "sso_unavailable",
      message: "Apple sign-in is unavailable in this browser.",
    });
    render(<AppleAuthButton />);
    await userEvent.click(screen.getByRole("button"));
    expect(
      await screen.findByText("Apple sign-in is unavailable in this browser."),
    ).toBeInTheDocument();
    expect(screen.getByRole("button")).not.toBeDisabled();
  });

  it("ignores clicks while disabled", async () => {
    render(<AppleAuthButton disabled />);
    await userEvent.click(screen.getByRole("button"));
    expect(signInWithApple).not.toHaveBeenCalled();
  });

  it("keeps the return path for the Apple round trip and lands on it", async () => {
    signInWithApple.mockImplementation(async () => {
      expect(window.sessionStorage.getItem("apparule_return_to")).toBe(
        "/dashboard/settings/account/delete",
      );
      return { ok: true, session: { account: { username: "kiki" } as never } };
    });
    render(<AppleAuthButton redirectTo="/dashboard/settings/account/delete" />);
    await userEvent.click(screen.getByRole("button"));
    await waitFor(() =>
      expect(push).toHaveBeenCalledWith("/dashboard/settings/account/delete"),
    );
  });

  it("lands on the dashboard, and keeps it, when given another site", async () => {
    signInWithApple.mockImplementation(async () => {
      expect(window.sessionStorage.getItem("apparule_return_to")).toBe(
        "/dashboard",
      );
      return { ok: true, session: { account: { username: "kiki" } as never } };
    });
    render(<AppleAuthButton redirectTo="//evil.example/steal" />);
    await userEvent.click(screen.getByRole("button"));
    await waitFor(() => expect(push).toHaveBeenCalledWith("/dashboard"));
  });
});
