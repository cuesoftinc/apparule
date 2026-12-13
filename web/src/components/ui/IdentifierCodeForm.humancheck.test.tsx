import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { act, render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { IdentifierCodeForm } from "./IdentifierCodeForm";
import type { EmailCodeRequestResult, HumanProof } from "@/auth/types";

vi.mock("next/navigation", () => ({ useRouter: () => ({ push: vi.fn() }) }));
vi.mock("@/config/env", () => ({ env: { turnstileSiteKey: "site-key" } }));

const requestEmailCode =
  vi.fn<(e: string, p?: HumanProof) => Promise<EmailCodeRequestResult>>();
const requestPhoneCode =
  vi.fn<(p: string, h?: HumanProof) => Promise<EmailCodeRequestResult>>();
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({
    requestEmailCode,
    verifyEmailCode: vi.fn(),
    requestPhoneCode,
    verifyPhoneCode: vi.fn(),
  }),
}));

// The widget is stubbed: the buttons play what Cloudflare would do.
let resetSignals: number[] = [];
vi.mock("@/components/ui/HumanCheck", () => ({
  HumanCheck: (props: {
    siteKey: string;
    onToken: (t: string | null) => void;
    onUnavailable: () => void;
    resetSignal?: number;
  }) => {
    resetSignals.push(props.resetSignal ?? 0);
    return (
      <div data-testid="widget" data-key={props.siteKey}>
        <button type="button" onClick={() => props.onToken("tok-1")}>
          solve one
        </button>
        <button type="button" onClick={() => props.onToken("tok-2")}>
          solve two
        </button>
        <button type="button" onClick={() => props.onToken(null)}>
          expire
        </button>
        <button type="button" onClick={() => props.onUnavailable()}>
          break
        </button>
      </div>
    );
  },
}));

const sent: EmailCodeRequestResult = {
  ok: true,
  expiresIn: 600,
  resendAfter: 30,
};

beforeEach(() => {
  requestEmailCode.mockReset().mockResolvedValue(sent);
  requestPhoneCode.mockReset().mockResolvedValue(sent);
  resetSignals = [];
});
afterEach(() => vi.useRealTimers());

async function enter(email = "grace@example.com") {
  await userEvent.type(screen.getByLabelText("Email or phone number"), email);
}
const submit = () =>
  userEvent.click(screen.getByRole("button", { name: "Continue" }));

describe("IdentifierCodeForm with the human check", () => {
  it("renders the check for the site key", () => {
    render(<IdentifierCodeForm phoneEnabled />);
    expect(screen.getByTestId("widget")).toHaveAttribute(
      "data-key",
      "site-key",
    );
  });

  it("sends the token the check already produced", async () => {
    render(<IdentifierCodeForm phoneEnabled />);
    await userEvent.click(screen.getByRole("button", { name: "solve one" }));
    await enter();
    await submit();
    expect(requestEmailCode).toHaveBeenCalledWith("grace@example.com", {
      platform: "web",
      token: "tok-1",
    });
    expect(await screen.findByLabelText("Six-digit code")).toBeInTheDocument();
  });

  it("waits for the token and sends it as soon as it arrives", async () => {
    render(<IdentifierCodeForm phoneEnabled />);
    await enter();
    await submit();
    expect(requestEmailCode).not.toHaveBeenCalled();
    // the typed address stays in full colour while the check runs
    const field = screen.getByLabelText("Email or phone number");
    expect(field).toHaveAttribute("readonly");
    expect(field).not.toBeDisabled();
    expect(field).toHaveValue("grace@example.com");
    await userEvent.click(screen.getByRole("button", { name: "solve one" }));
    await waitFor(() =>
      expect(requestEmailCode).toHaveBeenCalledWith("grace@example.com", {
        platform: "web",
        token: "tok-1",
      }),
    );
  });

  it("uses a token once: the check runs again after every request", async () => {
    render(<IdentifierCodeForm phoneEnabled />);
    await userEvent.click(screen.getByRole("button", { name: "solve one" }));
    await enter();
    await submit();
    await screen.findByLabelText("Six-digit code");
    expect(Math.max(...resetSignals)).toBe(1);
    // the old token is gone: a resend waits for the new one
    const resend = screen.getByRole("button", { name: /send a new code/i });
    expect(resend).toBeDisabled(); // within the resend gap
    expect(requestEmailCode).toHaveBeenCalledTimes(1);
  });

  it("does not send a token that expired", async () => {
    render(<IdentifierCodeForm phoneEnabled />);
    await userEvent.click(screen.getByRole("button", { name: "solve one" }));
    await userEvent.click(screen.getByRole("button", { name: "expire" }));
    await enter();
    await submit();
    expect(requestEmailCode).not.toHaveBeenCalled();
    await userEvent.click(screen.getByRole("button", { name: "solve two" }));
    await waitFor(() =>
      expect(requestEmailCode).toHaveBeenCalledWith("grace@example.com", {
        platform: "web",
        token: "tok-2",
      }),
    );
  });

  it("sends without a proof when the check cannot run, and lets the API decide", async () => {
    render(<IdentifierCodeForm phoneEnabled />);
    await userEvent.click(screen.getByRole("button", { name: "break" }));
    await enter();
    await submit();
    expect(requestEmailCode).toHaveBeenCalledWith(
      "grace@example.com",
      undefined,
    );
  });

  it("sends without a proof when the check breaks while the request waits", async () => {
    render(<IdentifierCodeForm phoneEnabled />);
    await enter();
    await submit();
    await userEvent.click(screen.getByRole("button", { name: "break" }));
    await waitFor(() =>
      expect(requestEmailCode).toHaveBeenCalledWith(
        "grace@example.com",
        undefined,
      ),
    );
  });

  it("stops waiting for a check that never answers", async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    render(<IdentifierCodeForm phoneEnabled />);
    await enter();
    await submit();
    expect(requestEmailCode).not.toHaveBeenCalled();
    await act(async () => {
      await vi.advanceTimersByTimeAsync(20_000);
    });
    expect(requestEmailCode).toHaveBeenCalledWith(
      "grace@example.com",
      undefined,
    );
  });

  it("shows the API's refusal of the proof and runs the check again", async () => {
    requestEmailCode.mockResolvedValue({
      ok: false,
      code: "human_proof_required",
      message: "We couldn't confirm this request comes from a person.",
    });
    render(<IdentifierCodeForm phoneEnabled />);
    await userEvent.click(screen.getByRole("button", { name: "solve one" }));
    await enter();
    await submit();
    expect(await screen.findByRole("alert")).toHaveTextContent(/from a person/);
    expect(Math.max(...resetSignals)).toBe(1);
    expect(screen.getByLabelText("Email or phone number")).toBeEnabled();
  });

  it("does not ask the check about a malformed address", async () => {
    render(<IdentifierCodeForm phoneEnabled />);
    await userEvent.type(
      screen.getByLabelText("Email or phone number"),
      "nope@",
    );
    await submit();
    expect(await screen.findByRole("alert")).toHaveTextContent(/valid email/);
    expect(requestEmailCode).not.toHaveBeenCalled();
  });

  it("keeps the address and shows no problem once the field holds a valid one", async () => {
    render(<IdentifierCodeForm phoneEnabled />);
    const field = screen.getByLabelText("Email or phone number");
    await submit();
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Enter an email or a phone number.",
    );
    await userEvent.type(field, "grace@example.com");
    expect(screen.queryByRole("alert")).not.toBeInTheDocument();
    await submit();
    expect(field).toHaveValue("grace@example.com");
    expect(screen.queryByRole("alert")).not.toBeInTheDocument();
  });

  it("reads the field itself when a fill never reached the state", async () => {
    render(<IdentifierCodeForm phoneEnabled />);
    await userEvent.click(screen.getByRole("button", { name: "solve one" }));
    const field = screen.getByLabelText<HTMLInputElement>(
      "Email or phone number",
    );
    field.value = "grace@example.com"; // an autofill that fired no input event
    await submit();
    expect(screen.queryByRole("alert")).not.toBeInTheDocument();
    expect(requestEmailCode).toHaveBeenCalledWith("grace@example.com", {
      platform: "web",
      token: "tok-1",
    });
  });

  it("sends the proof with a texted code too", async () => {
    render(<IdentifierCodeForm phoneEnabled />);
    await userEvent.click(screen.getByText("solve one"));
    await enter("+2348012345678");
    await submit();
    await waitFor(() =>
      expect(requestPhoneCode).toHaveBeenCalledWith("+2348012345678", {
        platform: "web",
        token: "tok-1",
      }),
    );
    expect(requestEmailCode).not.toHaveBeenCalled();
  });
});
