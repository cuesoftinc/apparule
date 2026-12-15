// The shell's gate: a held account (13 to 17, no parent's approval yet) sees
// only Parent Approval, and nothing of the app mounts behind it, so nothing
// asks the API for what it would refuse: the one list it reads is its
// parent approval notices, which the API serves it.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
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
vi.mock("./PhoneChrome", () => ({ phoneTabItems: () => [] }));

import { DashboardShell } from "./DashboardShell";
import { markBodyStepPending } from "@/lib/body-step";
import { parentConsentAs } from "@/mocks/parent-consent-fixtures";

function teen(consent: Partial<ParentConsent>): Account {
  return baseAccount({
    age_band: "13_17",
    parent_consent: { ...parentConsentAs("waiting"), ...consent },
  });
}

beforeEach(() => {
  list.mockClear();
  window.sessionStorage.clear();
});

describe("DashboardShell body step", () => {
  it("asks an adult who just answered the age step which body to show, before the app", () => {
    account = baseAccount({ age_band: "18_plus" });
    markBodyStepPending(account.id);
    render(
      <DashboardShell>
        <p>the feed</p>
      </DashboardShell>,
    );
    expect(screen.getByTestId("body-step")).toBeInTheDocument();
    expect(screen.queryByText("the feed")).toBeNull();
  });

  it("asks an adult account that never chose a body, however it reached the app", () => {
    account = baseAccount({ age_band: "18_plus", body_chosen: false });
    render(
      <DashboardShell>
        <p>the feed</p>
      </DashboardShell>,
    );
    expect(screen.getByTestId("body-step")).toBeInTheDocument();
  });

  it("never asks again once the step was skipped, though no body is chosen", () => {
    account = baseAccount({
      age_band: "18_plus",
      body_chosen: false,
      body_step_done: true,
    });
    render(
      <DashboardShell>
        <p>the feed</p>
      </DashboardShell>,
    );
    expect(screen.queryByTestId("body-step")).toBeNull();
    expect(screen.getByText("the feed")).toBeInTheDocument();
  });

  it("goes straight to the app when the step is not owed", () => {
    account = baseAccount({ age_band: "18_plus" });
    render(
      <DashboardShell>
        <p>the feed</p>
      </DashboardShell>,
    );
    expect(screen.queryByTestId("body-step")).toBeNull();
    expect(screen.getByText("the feed")).toBeInTheDocument();
  });
});

describe("DashboardShell age question", () => {
  // flows/trust-safety.md §6: every account that has not answered is asked at
  // sign-in, whatever this device kept from an earlier account.
  it("asks an account with no age answer", () => {
    account = baseAccount({ age_band: null });
    render(
      <DashboardShell>
        <p>the feed</p>
      </DashboardShell>,
    );
    expect(screen.getByTestId("age-step")).toBeInTheDocument();
    expect(screen.queryByText("the feed")).toBeNull();
  });

  it("does not ask an account that answered", () => {
    account = baseAccount({ age_band: "18_plus" });
    render(
      <DashboardShell>
        <p>the feed</p>
      </DashboardShell>,
    );
    expect(screen.queryByTestId("age-step")).toBeNull();
  });
});

describe("DashboardShell hold", () => {
  it.each([
    ["waiting", {}],
    ["declined", parentConsentAs("declined")],
    ["asked again", parentConsentAs("asked-again")],
    ["expired", parentConsentAs("expired")],
    ["forgotten", parentConsentAs("forgotten")],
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

  it("an approved teen gets the app", async () => {
    account = teen({ state: "approved" });
    render(
      <DashboardShell>
        <p>the feed</p>
      </DashboardShell>,
    );
    expect(screen.queryByTestId("parent-hold")).toBeNull();
    expect(screen.getByText("the feed")).toBeInTheDocument();
    await waitFor(() => expect(list).toHaveBeenCalled(), { timeout: 4000 });
  });
});
