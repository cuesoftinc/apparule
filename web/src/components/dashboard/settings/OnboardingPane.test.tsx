// B8 entry: which pane the onboarding route opens, decided once.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import { baseAccount } from "./settings-test-utils";

let account = baseAccount();
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({ account, refreshAccount: vi.fn() }),
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), back: vi.fn() }),
}));
vi.mock("../toast-context", () => ({
  useToasts: () => ({ showToast: vi.fn() }),
}));

import { OnboardingPane } from "./OnboardingPane";

beforeEach(() => {
  account = baseAccount();
});

describe("OnboardingPane", () => {
  it("opens Become a Designer for a customer", () => {
    render(<OnboardingPane />);
    expect(screen.getByTestId("designer-pane")).toBeInTheDocument();
  });

  it("opens the Payout Account for a designer", () => {
    account = baseAccount({ designer: { enabled: true, kyc_complete: false } });
    render(<OnboardingPane />);
    expect(screen.getByTestId("payout-pane")).toBeInTheDocument();
  });

  it("keeps Become a Designer open when the account turns into a designer", () => {
    const { rerender } = render(<OnboardingPane />);
    account = baseAccount({ designer: { enabled: true, kyc_complete: false } });
    rerender(<OnboardingPane />);
    expect(screen.getByTestId("designer-pane")).toBeInTheDocument();
    expect(screen.queryByTestId("payout-pane")).not.toBeInTheDocument();
  });
});
