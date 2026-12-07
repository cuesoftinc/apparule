// Settings · Parent Approval: where a 13 to 17 account's approval stands and
// a new link until a parent or guardian approves.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { ParentConsent } from "@/models";
import { ApiError } from "@/lib/api";
import {
  baseAccount,
  push,
  settingsData,
  showToast,
} from "./settings-test-utils";

let data = settingsData();
const refreshAccount = vi.fn();
const sendParentConsent = vi.fn();
vi.mock("./settings-context", () => ({ useSettingsData: () => data }));
vi.mock("@/auth/AuthContext", () => ({ useAuth: () => ({ refreshAccount }) }));
vi.mock("../toast-context", () => ({ useToasts: () => ({ showToast }) }));
vi.mock("next/navigation", () => ({ useRouter: () => ({ push }) }));
vi.mock("@/models/repositories/account-repo", () => ({
  accountRepo: { sendParentConsent: (e: string) => sendParentConsent(e) },
}));

import { ParentApprovalPane } from "./ParentApprovalPane";

function teen(consent: Partial<ParentConsent>) {
  return settingsData({
    account: baseAccount({
      age_band: "13_17",
      parent_consent: {
        state: "pending",
        parent_email: "mum@example.com",
        sent_at: "2026-12-07T10:00:00Z",
        expires_at: "2026-12-14T10:00:00Z",
        expired: false,
        ...consent,
      },
    }),
  });
}

beforeEach(() => {
  data = teen({});
  showToast.mockReset();
  sendParentConsent.mockReset().mockResolvedValue(baseAccount());
});

describe("ParentApprovalPane", () => {
  it("a waiting teen sees why, where the link went, and a new link", async () => {
    render(<ParentApprovalPane />);
    expect(
      screen.getByText(/you can look around but cannot post/),
    ).toBeInTheDocument();
    expect(screen.getByText("Sent To")).toBeInTheDocument();
    expect(screen.getByText("mum@example.com")).toBeInTheDocument();
    const field = screen.getByLabelText("Parent or Guardian Email");
    expect(field).toHaveValue("mum@example.com");

    await userEvent.clear(field);
    await userEvent.type(field, "dad@example.com");
    await userEvent.click(
      screen.getByRole("button", { name: "Send New Link" }),
    );

    expect(sendParentConsent).toHaveBeenCalledWith("dad@example.com");
    expect(showToast).toHaveBeenCalledWith({
      kind: "success",
      message: "Link sent to dad@example.com",
    });
    expect(data.reload).toHaveBeenCalled();
  });

  it("a too-soon link says to wait", async () => {
    sendParentConsent.mockRejectedValue(
      new ApiError("rate_limited", "wait", 429),
    );
    render(<ParentApprovalPane />);
    await userEvent.click(
      screen.getByRole("button", { name: "Send New Link" }),
    );

    expect(
      await screen.findByText(
        "Wait a few minutes before sending another link.",
      ),
    ).toBeInTheDocument();
    expect(showToast).not.toHaveBeenCalled();
  });

  it.each([
    [{ state: "declined" as const }, /declined your account/],
    [{ expired: true }, /expired\. Send them a new one/],
    [{ sent_at: null, parent_email: null }, /We have not emailed/],
  ])("each wait names its reason (%o)", (consent, text) => {
    data = teen(consent);
    render(<ParentApprovalPane />);
    expect(screen.getByText(text)).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: "Send New Link" }),
    ).toBeInTheDocument();
  });

  it("an approved teen has nothing to send", () => {
    data = teen({ state: "approved" });
    render(<ParentApprovalPane />);
    expect(
      screen.getByText("Your parent or guardian approved your account."),
    ).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Send New Link" })).toBeNull();
  });
});
