import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { IdentifierCodeForm } from "./IdentifierCodeForm";

vi.mock("next/navigation", () => ({ useRouter: () => ({ push: vi.fn() }) }));
vi.mock("@/config/env", () => ({ env: { turnstileSiteKey: "" } }));
const requestEmailCode = vi
  .fn()
  .mockResolvedValue({ ok: true, expiresIn: 600, resendAfter: 30 });
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({ requestEmailCode, verifyEmailCode: vi.fn() }),
}));
vi.mock("@/auth/turnstile", () => ({
  TURNSTILE_ACTION: "email-code",
  loadTurnstile: () => {
    throw new Error("the check must not load without a site key");
  },
}));

describe("IdentifierCodeForm without a site key", () => {
  it("shows no check and sends no proof", async () => {
    render(<IdentifierCodeForm phoneEnabled />);
    expect(screen.queryByTestId("human-check")).not.toBeInTheDocument();
    await userEvent.type(
      screen.getByLabelText("Email or phone number"),
      "a@b.co",
    );
    await userEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(requestEmailCode).toHaveBeenCalledWith("a@b.co", undefined);
  });
});
