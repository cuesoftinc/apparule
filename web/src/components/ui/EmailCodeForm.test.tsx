import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { EmailCodeForm } from "./EmailCodeForm";
import type { EmailCodeRequestResult, SignInResult } from "@/auth/types";

const push = vi.fn();
vi.mock("next/navigation", () => ({ useRouter: () => ({ push }) }));

const requestEmailCode =
  vi.fn<(e: string) => Promise<EmailCodeRequestResult>>();
const verifyEmailCode =
  vi.fn<(e: string, c: string) => Promise<SignInResult>>();
const requestPhoneCode =
  vi.fn<(p: string) => Promise<EmailCodeRequestResult>>();
const verifyPhoneCode =
  vi.fn<(p: string, c: string) => Promise<SignInResult>>();
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({
    requestEmailCode,
    verifyEmailCode,
    requestPhoneCode,
    verifyPhoneCode,
  }),
}));

beforeEach(() => {
  push.mockClear();
  requestEmailCode.mockReset();
  verifyEmailCode.mockReset();
});

async function sendCodeTo(email: string) {
  requestEmailCode.mockResolvedValue({
    ok: true,
    expiresIn: 600,
    resendAfter: 30,
  });
  await userEvent.type(screen.getByLabelText("Email address"), email);
  await userEvent.click(
    screen.getByRole("button", { name: "Continue with Email" }),
  );
}

describe("EmailCodeForm", () => {
  it("refuses a malformed address without calling the API", async () => {
    render(<EmailCodeForm />);
    await userEvent.type(screen.getByLabelText("Email address"), "nope");
    await userEvent.click(
      screen.getByRole("button", { name: "Continue with Email" }),
    );
    expect(await screen.findByRole("alert")).toHaveTextContent(/valid email/);
    expect(requestEmailCode).not.toHaveBeenCalled();
  });

  it("moves to the code step and names the address", async () => {
    render(<EmailCodeForm />);
    await sendCodeTo("grace@example.com");
    expect(requestEmailCode).toHaveBeenCalledWith(
      "grace@example.com",
      undefined,
    );
    expect(await screen.findByLabelText("Six-digit code")).toBeInTheDocument();
    expect(screen.getByText("grace@example.com")).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: /send a new code \(30s\)/i }),
    ).toBeDisabled();
  });

  it("shows the API's refusal and stays on the address step", async () => {
    requestEmailCode.mockResolvedValue({
      ok: false,
      code: "rate_limited",
      message: "Too many codes. Try again later.",
    });
    render(<EmailCodeForm />);
    await userEvent.type(screen.getByLabelText("Email address"), "g@x.co");
    await userEvent.click(
      screen.getByRole("button", { name: "Continue with Email" }),
    );
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Too many codes",
    );
    expect(screen.getByLabelText("Email address")).toBeInTheDocument();
  });

  it("keeps only digits and wants six of them", async () => {
    render(<EmailCodeForm />);
    await sendCodeTo("g@x.co");
    const field = await screen.findByLabelText("Six-digit code");
    await userEvent.type(field, "12a3");
    expect(field).toHaveValue("123");
    await userEvent.click(screen.getByRole("button", { name: "Sign In" }));
    expect(await screen.findByRole("alert")).toHaveTextContent(/six-digit/);
    expect(verifyEmailCode).not.toHaveBeenCalled();
  });

  it("signs in with a good code and routes to the dashboard", async () => {
    verifyEmailCode.mockResolvedValue({
      ok: true,
      session: { account: { username: "grace" } as never },
    });
    render(<EmailCodeForm />);
    await sendCodeTo("g@x.co");
    await userEvent.type(
      await screen.findByLabelText("Six-digit code"),
      "123456",
    );
    await userEvent.click(screen.getByRole("button", { name: "Sign In" }));
    await waitFor(() => expect(push).toHaveBeenCalledWith("/dashboard"));
    expect(verifyEmailCode).toHaveBeenCalledWith("g@x.co", "123456");
  });

  it.each([
    [
      "the path it was given",
      "/dashboard/settings/account/delete",
      "/dashboard/settings/account/delete",
    ],
    ["the dashboard for another site", "//evil.example/steal", "/dashboard"],
    ["the dashboard for a backslash host", "/\\evil.example", "/dashboard"],
  ])("lands on %s after the code", async (_, redirectTo, landing) => {
    verifyEmailCode.mockResolvedValue({
      ok: true,
      session: { account: { username: "grace" } as never },
    });
    render(<EmailCodeForm redirectTo={redirectTo} />);
    await sendCodeTo("g@x.co");
    await userEvent.type(
      await screen.findByLabelText("Six-digit code"),
      "123456",
    );
    await userEvent.click(screen.getByRole("button", { name: "Sign In" }));
    await waitFor(() => expect(push).toHaveBeenCalledWith(landing));
  });

  it("shows a wrong code and lets the user try again", async () => {
    verifyEmailCode.mockResolvedValue({
      ok: false,
      code: "code_invalid",
      message: "That code is wrong or has expired. Request a new one.",
    });
    render(<EmailCodeForm />);
    await sendCodeTo("g@x.co");
    await userEvent.type(
      await screen.findByLabelText("Six-digit code"),
      "000000",
    );
    await userEvent.click(screen.getByRole("button", { name: "Sign In" }));
    expect(await screen.findByRole("alert")).toHaveTextContent(
      /wrong or has expired/,
    );
    expect(push).not.toHaveBeenCalled();
    expect(screen.getByLabelText("Six-digit code")).toBeEnabled();
  });

  it("goes back to change the address", async () => {
    render(<EmailCodeForm />);
    await sendCodeTo("g@x.co");
    await userEvent.click(
      await screen.findByRole("button", { name: "Use a Different Email" }),
    );
    expect(screen.getByLabelText("Email address")).toBeInTheDocument();
  });

  it("signs in by phone: number, texted code, a resend timer", async () => {
    requestPhoneCode.mockResolvedValue({
      ok: true,
      expiresIn: 600,
      resendAfter: 30,
    });
    verifyPhoneCode.mockResolvedValue({ ok: true } as SignInResult);
    render(<EmailCodeForm channel="phone" />);
    await userEvent.type(screen.getByLabelText("Phone number"), "0801");
    await userEvent.click(
      screen.getByRole("button", { name: "Continue with Phone" }),
    );
    expect(await screen.findByRole("alert")).toHaveTextContent(/country code/);
    expect(requestPhoneCode).not.toHaveBeenCalled();
    await userEvent.clear(screen.getByLabelText("Phone number"));
    await userEvent.type(
      screen.getByLabelText("Phone number"),
      "+2348012345678",
    );
    await userEvent.click(
      screen.getByRole("button", { name: "Continue with Phone" }),
    );
    expect(requestPhoneCode).toHaveBeenCalledWith("+2348012345678", undefined);
    expect(
      await screen.findByRole("button", { name: /Send a New Code \(30s\)/ }),
    ).toBeDisabled();
    await userEvent.type(screen.getByLabelText("Six-digit code"), "123456");
    await userEvent.click(screen.getByRole("button", { name: "Sign In" }));
    await waitFor(() =>
      expect(verifyPhoneCode).toHaveBeenCalledWith("+2348012345678", "123456"),
    );
    expect(verifyEmailCode).not.toHaveBeenCalled();
  });
});
