// The shell's gate: a held account (13 to 17, no parent's approval yet) sees
// only Parent Approval, and nothing of the app mounts behind it, so nothing
// asks the API for what it would refuse: the one list it reads is its
// parent approval notices, which the API serves it.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import type { Account, ParentConsent } from "@/models";
import { baseAccount } from "./settings/settings-test-utils";

vi.mock("next/navigation", () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
  usePathname: () => "/dashboard",
}));
let account: Account | null = null;
const refreshAccount = vi.fn(() => Promise.resolve());
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({
    status: "signed_in",
    account,
    refreshAccount,
    signOut: vi.fn(() => Promise.resolve()),
  }),
}));
const list = vi.fn(() => Promise.resolve({ items: [], next_cursor: null }));
vi.mock("@/models/repositories/notifications-repo", () => ({
  notificationsRepo: { list: () => list(), markRead: vi.fn() },
}));
vi.mock("@/controllers/use-capabilities", () => ({
  CapabilitiesProvider: ({ children }: { children: React.ReactNode }) =>
    children,
  useCapability: () => false,
  useCapabilities: () => ({}),
}));

vi.mock("@/components/ui/NavRail", () => ({
  NavRail: () => <nav aria-label="Rail" />,
  DEFAULT_NAV_ITEMS: [],
}));
vi.mock("./PhoneChrome", () => ({ PhoneTabBar: () => null }));

import { DashboardShell } from "./DashboardShell";

function teen(consent: Partial<ParentConsent>): Account {
  return baseAccount({
    age_band: "13_17",
    parent_consent: {
      state: "pending",
      parent_email: "mum@example.com",
      sent_at: "2026-12-07T10:00:00Z",
      expires_at: "2026-12-14T10:00:00Z",
      expired: false,
      declined_by: null,
      ...consent,
    },
  });
}

beforeEach(() => {
  list.mockClear();
});

describe("DashboardShell hold", () => {
  it.each([
    ["waiting", {}],
    [
      "declined",
      { state: "declined" as const, declined_by: "mum@example.com" },
    ],
    ["expired", { expired: true }],
  ])("a %s teen sees only Parent Approval", (_, consent) => {
    account = teen(consent);
    render(
      <DashboardShell>
        <p>the feed</p>
      </DashboardShell>,
    );
    expect(screen.getByTestId("parent-hold")).toBeInTheDocument();
    expect(screen.getByTestId("parent-approval-pane")).toBeInTheDocument();
    expect(screen.queryByText("the feed")).toBeNull();
    // Parent Approval's notices only; the app's own activity list never mounts.
    expect(list).toHaveBeenCalledTimes(1);
  });

  it("an approved teen gets the app", () => {
    account = teen({ state: "approved" });
    render(
      <DashboardShell>
        <p>the feed</p>
      </DashboardShell>,
    );
    expect(screen.queryByTestId("parent-hold")).toBeNull();
    expect(screen.getByText("the feed")).toBeInTheDocument();
    expect(list).toHaveBeenCalled();
  });
});
