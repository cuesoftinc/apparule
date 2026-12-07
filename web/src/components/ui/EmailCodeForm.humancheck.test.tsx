import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { act, render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { EmailCodeForm } from "./EmailCodeForm";
import type { EmailCodeRequestResult, HumanProof } from "@/auth/types";

vi.mock("next/navigation", () => ({ useRouter: () => ({ push: vi.fn() }) }));
vi.mock("@/config/env", () => ({ env: { turnstileSiteKey: "site-key" } }));

const requestEmailCode =
  vi.fn<(e: string, p?: HumanProof) => Promise<EmailCodeRequestResult>>();
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({ requestEmailCode, verifyEmailCode: vi.fn() }),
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
  resetSignals = [];
});
afterEach(() => vi.useRealTimers());

async function enter(email = "grace@example.com") {
  await userEvent.type(screen.getByLabelText("Email address"), email);
}
const submit = () =>
  userEvent.click(screen.getByRole("button", { name: "Continue with Email" }));

describe("EmailCodeForm with the human check", () => {
  it("renders the check for the site key", () => {
    render(<EmailCodeForm />);
    expect(screen.getByTestId("widget")).toHaveAttribute(
      "data-key",
      "site-key",
    );
  });

  it("sends the token the check already produced", async () => {
    render(<EmailCodeForm />);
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
    render(<EmailCodeForm />);
    await enter();
    await submit();
    expect(requestEmailCode).not.toHaveBeenCalled();
    expect(screen.getByLabelText("Email address")).toBeDisabled();
    await userEvent.click(screen.getByRole("button", { name: "solve one" }));
    await waitFor(() =>
      expect(requestEmailCode).toHaveBeenCalledWith("grace@example.com", {
        platform: "web",
        token: "tok-1",
      }),
    );
  });

  it("uses a token once: the check runs again after every request", async () => {
    render(<EmailCodeForm />);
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
    render(<EmailCodeForm />);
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
    render(<EmailCodeForm />);
    await userEvent.click(screen.getByRole("button", { name: "break" }));
    await enter();
    await submit();
    expect(requestEmailCode).toHaveBeenCalledWith(
      "grace@example.com",
      undefined,
    );
  });

  it("sends without a proof when the check breaks while the request waits", async () => {
    render(<EmailCodeForm />);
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
    render(<EmailCodeForm />);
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
    render(<EmailCodeForm />);
    await userEvent.click(screen.getByRole("button", { name: "solve one" }));
    await enter();
    await submit();
    expect(await screen.findByRole("alert")).toHaveTextContent(/from a person/);
    expect(Math.max(...resetSignals)).toBe(1);
    expect(screen.getByLabelText("Email address")).toBeEnabled();
  });

  it("does not ask the check about a malformed address", async () => {
    render(<EmailCodeForm />);
    await userEvent.type(screen.getByLabelText("Email address"), "nope");
    await submit();
    expect(await screen.findByRole("alert")).toHaveTextContent(/valid email/);
    expect(requestEmailCode).not.toHaveBeenCalled();
  });
});
