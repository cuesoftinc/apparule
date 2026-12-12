// Parent Approval: where a 13 to 17 account's approval stands and a new link
// until a parent or guardian approves; after a decline only that parent; the
// held screen's Help, Log Out and Delete Account.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { ParentConsent } from "@/models";
import { ApiError } from "@/lib/api";
import {
  PARENT_CONSENT_FIXTURES,
  parentConsentAs,
} from "@/mocks/parent-consent-fixtures";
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
const signOut = vi.fn(() => Promise.resolve());
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({ refreshAccount, signOut }),
}));
vi.mock("../toast-context", () => ({ useToasts: () => ({ showToast }) }));
const replace = vi.fn();
vi.mock("next/navigation", () => ({ useRouter: () => ({ push, replace }) }));
vi.mock("@/models/repositories/account-repo", () => ({
  accountRepo: {
    sendParentConsent: (parent: { name: string; email: string }) =>
      sendParentConsent(parent),
  },
}));
vi.mock("@/models/repositories/notifications-repo", () => ({
  notificationsRepo: {
    list: () => Promise.resolve({ items: [], next_cursor: null }),
    markRead: () => Promise.resolve(),
  },
}));

import { ParentApprovalPane, ParentApprovalView } from "./ParentApprovalPane";

function teen(consent: Partial<ParentConsent>) {
  return settingsData({
    account: baseAccount({
      age_band: "13_17",
      parent_consent: { ...parentConsentAs("waiting"), ...consent },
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
      screen.getByText(
        "Your parent or guardian has not approved your account yet. You can use Apparule once they do.",
      ),
    ).toBeInTheDocument();
    expect(screen.queryByText(/look around/)).toBeNull();
    expect(screen.getByText("Expires 14 December 2026")).toBeInTheDocument();
    expect(screen.getByText("Sent To")).toBeInTheDocument();
    expect(screen.getByText("mum@example.com")).toBeInTheDocument();
    expect(screen.getByTestId("parent-consent-name")).toHaveTextContent(
      "Ngozi Adeyemi",
    );
    expect(screen.getByLabelText("Parent or Guardian Name")).toHaveValue(
      "Ngozi Adeyemi",
    );
    const field = screen.getByLabelText("Parent or Guardian Email");
    expect(field).toHaveValue("mum@example.com");

    await userEvent.clear(field);
    await userEvent.type(field, "dad@example.com");
    await userEvent.click(
      screen.getByRole("button", { name: "Send New Link" }),
    );

    expect(sendParentConsent).toHaveBeenCalledWith({
      name: "Ngozi Adeyemi",
      email: "dad@example.com",
    });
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
    [parentConsentAs("declined"), /declined your account/],
    [parentConsentAs("expired"), /expired\. Send them a new one/],
    [{ sent_at: null, parent_email: null }, /We have not emailed/],
  ])("each wait names its reason (%o)", (consent, text) => {
    data = teen(consent);
    render(<ParentApprovalPane />);
    expect(screen.getByText(text)).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: "Send New Link" }),
    ).toBeInTheDocument();
  });

  it("the daily limit says so", async () => {
    sendParentConsent.mockRejectedValue(
      new ApiError("rate_limited", "today", 429, {
        reason: "parent_consent_daily_limit",
      }),
    );
    render(<ParentApprovalPane />);
    await userEvent.click(
      screen.getByRole("button", { name: "Send New Link" }),
    );

    expect(
      await screen.findByText("Too many links sent today. Try again tomorrow."),
    ).toBeInTheDocument();
  });

  it("after a decline only the parent who declined can be asked", async () => {
    data = teen(parentConsentAs("declined"));
    render(<ParentApprovalPane />);
    const field = screen.getByLabelText("Parent or Guardian Email");
    expect(field).toHaveValue("mum@example.com");
    expect(field).toHaveAttribute("readonly");
    expect(
      screen.getByText(
        "Only the parent or guardian who declined can be asked again. To ask someone else, contact support.",
      ),
    ).toBeInTheDocument();
    await userEvent.click(
      screen.getByRole("button", { name: "Send New Link" }),
    );
    expect(sendParentConsent).toHaveBeenCalledWith({
      name: "Ngozi Adeyemi",
      email: "mum@example.com",
    });
  });

  it("a new link needs a name, and sends the corrected one", async () => {
    render(<ParentApprovalPane />);
    const name = screen.getByLabelText("Parent or Guardian Name");
    await userEvent.clear(name);
    await userEvent.click(
      screen.getByRole("button", { name: "Send New Link" }),
    );
    expect(
      screen.getByText(
        "Enter your parent or guardian's name (2 to 80 characters).",
      ),
    ).toBeInTheDocument();
    expect(sendParentConsent).not.toHaveBeenCalled();

    await userEvent.type(name, "Tunde Adeyemi");
    await userEvent.click(
      screen.getByRole("button", { name: "Send New Link" }),
    );
    expect(sendParentConsent).toHaveBeenCalledWith({
      name: "Tunde Adeyemi",
      email: "mum@example.com",
    });
  });

  it("another address after a decline is refused in plain words", async () => {
    sendParentConsent.mockRejectedValue(
      new ApiError("parent_consent_declined", "declined", 409),
    );
    render(<ParentApprovalPane />);
    await userEvent.click(
      screen.getByRole("button", { name: "Send New Link" }),
    );
    expect(
      await screen.findByText(/Only the parent or guardian who declined/),
    ).toBeInTheDocument();
  });

  it("the held screen has Help, Log Out and Delete Account and no way back", async () => {
    const onDelete = vi.fn();
    render(
      <ParentApprovalView
        account={teen({}).account}
        loading={false}
        failed={false}
        reload={() => {}}
        held
        onDelete={onDelete}
      />,
    );
    expect(screen.queryByRole("button", { name: /back/i })).toBeNull();
    expect(screen.getByText("Contact Support")).toBeInTheDocument();
    expect(screen.getByText("Terms of Service")).toBeInTheDocument();
    expect(screen.getByText("Privacy Policy")).toBeInTheDocument();
    await userEvent.click(screen.getByTestId("parent-hold-delete"));
    expect(onDelete).toHaveBeenCalled();
    await userEvent.click(screen.getByTestId("parent-hold-log-out"));
    expect(signOut).toHaveBeenCalled();
  });

  it("the Settings pane has none of the held screen's rows", () => {
    data = teen({ state: "approved" });
    render(<ParentApprovalPane />);
    expect(screen.queryByText("Log Out")).toBeNull();
    expect(screen.queryByText("Delete Account")).toBeNull();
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

// The Sent To line follows what GET /me sends: an open link shows when it
// expires; once a parent answered (the API sends no expires_at) it shows when
// it was sent; a forgotten address shows no line.
describe("Sent To", () => {
  const want: Record<string, RegExp | null> = {
    waiting: /^Expires 14 December 2026$/,
    declined: /^Sent 7 December 2026$/,
    "asked-again": /^Expires 14 December 2026$/,
    expired: /^Sent 7 December 2026$/,
    forgotten: null,
    approved: /^Sent 7 December 2026$/,
  };
  it.each(PARENT_CONSENT_FIXTURES)("%s", (kind) => {
    data = teen(parentConsentAs(kind));
    render(<ParentApprovalPane />);
    const row = screen.queryByTestId("parent-consent-sent-to");
    const line = want[kind];
    if (line === null) {
      expect(row).toBeNull();
      return;
    }
    expect(row).not.toBeNull();
    const notes = Array.from(row!.querySelectorAll("span")).map(
      (s) => s.textContent ?? "",
    );
    expect(notes.some((t) => line.test(t))).toBe(true);
    expect(notes.some((t) => /^Expires /.test(t))).toBe(
      line.source.includes("Expires"),
    );
  });
});
