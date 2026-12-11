import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { IdentifierCodeForm } from "./IdentifierCodeForm";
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
  requestPhoneCode.mockReset();
  verifyPhoneCode.mockReset();
});

async function sendCodeTo(email: string) {
  requestEmailCode.mockResolvedValue({
    ok: true,
    expiresIn: 600,
    resendAfter: 30,
  });
  await userEvent.type(screen.getByLabelText("Email or phone number"), email);
  await userEvent.click(screen.getByRole("button", { name: "Continue" }));
}

describe("IdentifierCodeForm", () => {
  it("moves to the code step and names the address", async () => {
    render(<IdentifierCodeForm phoneEnabled />);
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
    render(<IdentifierCodeForm phoneEnabled />);
    await userEvent.type(
      screen.getByLabelText("Email or phone number"),
      "g@x.co",
    );
    await userEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Too many codes",
    );
    expect(screen.getByLabelText("Email or phone number")).toBeInTheDocument();
  });

  it("keeps only digits and wants six of them", async () => {
    render(<IdentifierCodeForm phoneEnabled />);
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
    render(<IdentifierCodeForm phoneEnabled />);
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
    render(<IdentifierCodeForm phoneEnabled redirectTo={redirectTo} />);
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
    render(<IdentifierCodeForm phoneEnabled />);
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
    render(<IdentifierCodeForm phoneEnabled />);
    await sendCodeTo("g@x.co");
    await userEvent.click(
      await screen.findByRole("button", { name: "Use a Different Email" }),
    );
    expect(screen.getByLabelText("Email or phone number")).toBeInTheDocument();
  });

  it("signs in by phone: number, texted code, a resend timer", async () => {
    requestPhoneCode.mockResolvedValue({
      ok: true,
      expiresIn: 600,
      resendAfter: 30,
    });
    verifyPhoneCode.mockResolvedValue({ ok: true } as SignInResult);
    render(<IdentifierCodeForm phoneEnabled />);
    await userEvent.type(
      screen.getByLabelText("Email or phone number"),
      "+234 801 234 5678",
    );
    await userEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(requestPhoneCode).toHaveBeenCalledWith("+2348012345678", undefined);
    expect(requestEmailCode).not.toHaveBeenCalled();
    expect(
      await screen.findByText(/We texted a six-digit code to/),
    ).toBeInTheDocument();
    expect(screen.getByText("+2348012345678")).toBeInTheDocument();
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

describe("IdentifierCodeForm: one field, one Continue", () => {
  afterEach(() => vi.restoreAllMocks());

  const field = () => screen.getByLabelText("Email or phone number");
  const languages = (...tags: string[]) =>
    vi.spyOn(window.navigator, "languages", "get").mockReturnValue(tags);
  const accepted = { ok: true, expiresIn: 600, resendAfter: 30 } as const;

  it("is one field and one Continue button, with the sign-in autofill hints", () => {
    render(<IdentifierCodeForm phoneEnabled />);
    expect(screen.getAllByRole("textbox")).toHaveLength(1);
    expect(screen.getAllByRole("button")).toHaveLength(1);
    expect(field()).toHaveAttribute("autocomplete", "username");
    expect(field()).toHaveAttribute("inputmode", "email");
    expect(field()).toHaveAttribute("placeholder", "Email or phone number");
    expect(
      screen.queryByRole("button", { name: /with (email|phone)/i }),
    ).not.toBeInTheDocument();
  });

  it.each([
    ["nothing", ""],
    ["a word", "hello"],
    ["too few digits", "0801"],
    ["letters among digits", "0801 abc 4567"],
  ])("asks for an email or a phone number on %s", async (_name, typed) => {
    render(<IdentifierCodeForm phoneEnabled />);
    if (typed) await userEvent.type(field(), typed);
    await userEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Enter an email or a phone number.",
    );
    expect(requestEmailCode).not.toHaveBeenCalled();
    expect(requestPhoneCode).not.toHaveBeenCalled();
  });

  it("sends an emailed code for anything with an @", async () => {
    requestEmailCode.mockResolvedValue(accepted);
    render(<IdentifierCodeForm phoneEnabled />);
    await userEvent.type(field(), "grace@example.com");
    await userEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(requestEmailCode).toHaveBeenCalledWith(
      "grace@example.com",
      undefined,
    );
    expect(requestPhoneCode).not.toHaveBeenCalled();
    expect(
      await screen.findByText(/We sent a six-digit code to/),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: "Use a Different Email" }),
    ).toBeInTheDocument();
  });

  it("refuses a malformed email without calling the API", async () => {
    render(<IdentifierCodeForm phoneEnabled />);
    await userEvent.type(field(), "grace@nowhere");
    await userEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(await screen.findByRole("alert")).toHaveTextContent(/valid email/);
    expect(requestEmailCode).not.toHaveBeenCalled();
  });

  it("turns a local number into E.164 with the browser's country", async () => {
    languages("en-NG", "en");
    requestPhoneCode.mockResolvedValue(accepted);
    render(<IdentifierCodeForm phoneEnabled />);
    await userEvent.type(field(), "0801 234 5678");
    await userEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(requestPhoneCode).toHaveBeenCalledWith("+2348012345678", undefined);
    expect(await screen.findByText("+2348012345678")).toBeInTheDocument();
  });

  it("follows the browser's country, never a fixed one", async () => {
    languages("en-GB");
    requestPhoneCode.mockResolvedValue(accepted);
    render(<IdentifierCodeForm phoneEnabled />);
    await userEvent.type(field(), "07911 123456");
    await userEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(requestPhoneCode).toHaveBeenCalledWith("+447911123456", undefined);
  });

  it("asks for the country code when the browser names no country", async () => {
    languages("en");
    render(<IdentifierCodeForm phoneEnabled />);
    await userEvent.type(field(), "0801 234 5678");
    await userEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Enter your number with its country code, starting with +.",
    );
    expect(requestPhoneCode).not.toHaveBeenCalled();
  });

  it("resends a texted code to the number the code step names", async () => {
    languages("en-NG");
    requestPhoneCode.mockResolvedValue({ ...accepted, resendAfter: 0 });
    render(<IdentifierCodeForm phoneEnabled />);
    await userEvent.type(field(), "08012345678");
    await userEvent.click(screen.getByRole("button", { name: "Continue" }));
    await userEvent.click(
      await screen.findByRole("button", { name: "Send a New Code" }),
    );
    await waitFor(() => expect(requestPhoneCode).toHaveBeenCalledTimes(2));
    expect(requestPhoneCode).toHaveBeenLastCalledWith(
      "+2348012345678",
      undefined,
    );
    expect(requestEmailCode).not.toHaveBeenCalled();
  });

  it("goes back to change the number", async () => {
    requestPhoneCode.mockResolvedValue(accepted);
    render(<IdentifierCodeForm phoneEnabled />);
    await userEvent.type(field(), "+14155550132");
    await userEvent.click(screen.getByRole("button", { name: "Continue" }));
    await userEvent.click(
      await screen.findByRole("button", { name: "Use a Different Number" }),
    );
    expect(field()).toHaveValue("+14155550132");
  });

  it("takes an email only, and says so, where texted codes are off", async () => {
    render(<IdentifierCodeForm />);
    const email = screen.getByLabelText("Email address");
    await userEvent.type(email, "+234 801 234 5678");
    await userEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(await screen.findByRole("alert")).toHaveTextContent(/valid email/);
    expect(requestPhoneCode).not.toHaveBeenCalled();
  });
});
