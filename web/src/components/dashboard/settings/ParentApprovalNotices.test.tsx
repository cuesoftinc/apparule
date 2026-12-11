// Parent Approval lists the parent's answers (approved, declined, expired) on
// the web, held or not, and a notice newer than the ones shown reads the
// account again, so the state and the hold follow the answer. The address the
// link went to is shown whole.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, render, screen, waitFor } from "@testing-library/react";
import type { Notification } from "@/models";
import { baseAccount } from "./settings-test-utils";

const list = vi.fn();
const markRead = vi.fn<(ids?: string[]) => Promise<void>>(() =>
  Promise.resolve(),
);
vi.mock("@/models/repositories/notifications-repo", () => ({
  notificationsRepo: {
    list: () => list(),
    markRead: (ids?: string[]) => markRead(ids),
  },
}));
vi.mock("@/models/repositories/account-repo", () => ({
  accountRepo: { sendParentConsent: vi.fn() },
}));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({ refreshAccount: vi.fn(), signOut: vi.fn() }),
}));
vi.mock("../toast-context", () => ({
  useToasts: () => ({ showToast: vi.fn() }),
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
}));

import { ParentApprovalView } from "./ParentApprovalPane";
import { parentConsentAs } from "@/mocks/parent-consent-fixtures";

function notice(
  id: string,
  kind: Notification["kind"],
  text: string,
  at: string,
): Notification {
  return {
    id,
    account_id: "acc-kiki",
    kind,
    payload_ref: "kiki.adeyemi",
    text,
    actor: null,
    thumb_url: null,
    read_at: null,
    created_at: at,
  } as Notification;
}

const declined = notice(
  "n1",
  "parent_consent_declined",
  "Your parent or guardian declined your account. You can ask them again from Parent Approval.",
  "2026-12-07T11:00:00Z",
);
const like = notice(
  "n0",
  "like",
  "someone liked your look",
  "2026-12-07T12:00:00Z",
);

function heldAccount(email = "mum@example.com") {
  return baseAccount({
    age_band: "13_17",
    parent_consent: parentConsentAs("declined", { email }),
  });
}

beforeEach(() => {
  list.mockReset();
  markRead.mockClear();
});

describe("Parent Approval notices", () => {
  it("a held account sees its parent's answer, and only those notices", async () => {
    list.mockResolvedValue({ items: [like, declined], next_cursor: null });
    render(
      <ParentApprovalView
        account={heldAccount()}
        loading={false}
        failed={false}
        reload={vi.fn()}
        held
      />,
    );
    const rows = await screen.findByTestId("parent-consent-notices");
    expect(rows.querySelectorAll("[data-kind]")).toHaveLength(1);
    expect(
      rows.querySelector('[data-kind="parent_consent_declined"]'),
    ).not.toBeNull();
    expect(screen.getByText(declined.text)).toBeInTheDocument();
    expect(screen.queryByText(like.text)).toBeNull();
    // A notice row here opens nothing, so it is not a button.
    expect(rows.querySelector("button")).toBeNull();
    await waitFor(() => expect(markRead).toHaveBeenCalledWith(["n1"]));
  });

  it("a new notice when the tab comes back reads the account again", async () => {
    list.mockResolvedValue({ items: [declined], next_cursor: null });
    const reload = vi.fn();
    render(
      <ParentApprovalView
        account={heldAccount()}
        loading={false}
        failed={false}
        reload={reload}
        held
      />,
    );
    await screen.findByTestId("parent-consent-notices");
    expect(reload).not.toHaveBeenCalled();
    const approved = notice(
      "n2",
      "parent_consent_approved",
      "Your parent or guardian approved your account.",
      "2026-12-08T09:00:00Z",
    );
    list.mockResolvedValue({ items: [approved, declined], next_cursor: null });
    await act(async () => {
      window.dispatchEvent(new Event("focus"));
    });
    await waitFor(() => expect(reload).toHaveBeenCalledTimes(1));
    expect(await screen.findByText(approved.text)).toBeInTheDocument();
  });

  it("the address the link went to is shown whole, the date under it", async () => {
    list.mockResolvedValue({ items: [], next_cursor: null });
    const long = "grandmother.and.guardian@family-example.co.uk";
    render(
      <ParentApprovalView
        account={heldAccount(long)}
        loading={false}
        failed={false}
        reload={vi.fn()}
        held
      />,
    );
    const row = screen.getByTestId("parent-consent-sent-to");
    const address = screen.getByText(long);
    expect(row).toContainElement(address);
    expect(address.className).not.toMatch(/\btruncate\b/);
    expect(address.className).toMatch(/overflow-wrap:anywhere/);
    // Declined: GET /me sends no expiry, so the line says when it was sent.
    expect(screen.getByText("Sent 7 December 2026")).toBeInTheDocument();
    expect(screen.queryByText(/^Expires /)).toBeNull();
    // Nothing sits beside the address to squeeze it.
    expect(row.children).toHaveLength(2);
  });
});
