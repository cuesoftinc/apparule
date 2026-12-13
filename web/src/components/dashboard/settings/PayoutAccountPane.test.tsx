// Payout Account pane (B8, C13): the Figma states from empty to confirmed.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";
import { baseAccount, push, showToast } from "./settings-test-utils";

const resolveBank = vi.fn();
const attachPayoutAccount = vi.fn();
const banks = vi.fn();
const payoutAccount = vi.fn();
const connectOnboarding = vi.fn();
const connectDashboard = vi.fn();
const NIGERIA = {
  country: "NG",
  available: true,
  items: [
    { code: "058", name: "Guaranty Trust Bank", country: "NG" },
    { code: "044", name: "Access Bank", country: "NG" },
  ],
};
const refreshAccount = vi.fn();
let account = baseAccount({ designer: { enabled: true, kyc_complete: false } });
vi.mock("@/models/repositories/designer-repo", () => ({
  designerRepo: {
    resolveBank: (...a: unknown[]) => resolveBank(...a),
    attachPayoutAccount: (...a: unknown[]) => attachPayoutAccount(...a),
    banks: () => banks(),
    payoutAccount: () => payoutAccount(),
    connectOnboarding: () => connectOnboarding(),
    connectDashboard: () => connectDashboard(),
  },
}));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({ account, refreshAccount }),
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, replace: vi.fn(), back: vi.fn() }),
}));
vi.mock("../toast-context", () => ({ useToasts: () => ({ showToast }) }));

import { PayoutAccountPane } from "./PayoutAccountPane";

const resolved = {
  account_name: "KIKI ADEYEMI",
  bank_code: "058",
  account_number: "0123456789",
};

async function pickBank(name = "Guaranty Trust Bank") {
  await userEvent.click(await screen.findByLabelText("Bank"));
  await userEvent.click(await screen.findByRole("option", { name }));
}

async function fill(number = "0123456789") {
  await pickBank();
  await userEvent.type(await screen.findByLabelText("Account Number"), number);
}

beforeEach(() => {
  resolveBank.mockReset();
  attachPayoutAccount.mockReset();
  banks.mockReset();
  payoutAccount.mockReset();
  connectOnboarding.mockReset();
  connectDashboard.mockReset();
  banks.mockResolvedValue(NIGERIA);
  refreshAccount.mockReset();
  push.mockReset();
  showToast.mockReset();
  account = baseAccount({ designer: { enabled: true, kyc_complete: false } });
});

describe("PayoutAccountPane", () => {
  it("opens on the unavailable line, with no form, for an account the API never pays", () => {
    account = baseAccount({
      designer: {
        enabled: true,
        kyc_complete: false,
        payouts_available: false,
      },
    });
    render(<PayoutAccountPane />);
    expect(screen.getByTestId("payouts-unavailable")).toHaveTextContent(
      "Payout details can't be added to this account.",
    );
    expect(screen.queryByLabelText("Account Number")).not.toBeInTheDocument();
    expect(
      screen.getAllByRole("button").map((b) => b.getAttribute("aria-label")),
    ).toEqual(["Back"]);
  });

  it("starts with Continue off and a 10 digits hint", async () => {
    render(<PayoutAccountPane />);
    expect(await screen.findByText("10 digits")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Continue" })).toBeDisabled();
    expect(screen.getByLabelText("Bank")).toHaveTextContent("Select your bank");
  });

  it("keeps Continue off until a bank is chosen", async () => {
    render(<PayoutAccountPane />);
    await userEvent.type(
      await screen.findByLabelText("Account Number"),
      "0123456789",
    );
    expect(screen.getByRole("button", { name: "Continue" })).toBeDisabled();
    await pickBank("Access Bank");
    expect(screen.getByRole("button", { name: "Continue" })).toBeEnabled();
  });

  it("keeps only digits, at most ten, and turns Continue on", async () => {
    render(<PayoutAccountPane />);
    await fill("01a2345-6789999");
    expect(screen.getByLabelText("Account Number")).toHaveValue("0123456789");
    expect(screen.getByRole("button", { name: "Continue" })).toBeEnabled();
  });

  it("resolves, shows the account name and confirms to Earnings", async () => {
    resolveBank.mockResolvedValue(resolved);
    attachPayoutAccount.mockResolvedValue({ kyc_state: "verified" });
    render(<PayoutAccountPane />);
    await fill();
    await userEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(resolveBank).toHaveBeenCalledWith("058", "0123456789");
    expect(await screen.findByTestId("resolved-name")).toHaveTextContent(
      "Account name: KIKI ADEYEMI",
    );
    await userEvent.click(
      screen.getByRole("button", { name: "Confirm Account" }),
    );
    expect(attachPayoutAccount).toHaveBeenCalledWith("058", "0123456789");
    await waitFor(() =>
      expect(push).toHaveBeenCalledWith("/dashboard/earnings"),
    );
    expect(refreshAccount).toHaveBeenCalled();
    expect(showToast).toHaveBeenCalledWith({
      kind: "success",
      message: "Payout account saved",
    });
  });

  it("shows the checking state while Paystack answers", async () => {
    resolveBank.mockReturnValue(new Promise(() => {}));
    render(<PayoutAccountPane />);
    await fill();
    await userEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(await screen.findByTestId("resolving")).toHaveTextContent(
      "Checking this account with Paystack…",
    );
    expect(screen.getByLabelText("Account Number")).toBeDisabled();
    expect(screen.getByRole("button", { name: "Loading" })).toBeDisabled();
  });

  it("shows the mismatch with Try Again and no support link yet", async () => {
    resolveBank.mockRejectedValue(
      new ApiError(
        "bank_name_mismatch",
        "This account name doesn't match your verified name. Check the number and try again.",
        422,
      ),
    );
    render(<PayoutAccountPane />);
    await fill("1111111111");
    await userEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(await screen.findByTestId("resolution-error")).toHaveTextContent(
      "This account name doesn't match your verified name. Check the number and try again.",
    );
    expect(
      screen.queryByRole("link", { name: "Contact Support" }),
    ).not.toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(screen.queryByTestId("resolution-error")).not.toBeInTheDocument();
  });

  it("offers Contact Support after three failed tries", async () => {
    resolveBank.mockRejectedValue(new Error("down"));
    render(<PayoutAccountPane />);
    await fill();
    for (let attempt = 1; attempt <= 3; attempt += 1) {
      await userEvent.click(screen.getByRole("button", { name: "Continue" }));
      await screen.findByTestId("resolution-error");
      if (attempt < 3) {
        await userEvent.click(
          screen.getByRole("button", { name: "Try Again" }),
        );
      }
    }
    expect(await screen.findByTestId("resolution-error")).toHaveTextContent(
      "We couldn't verify this account after 3 tries.",
    );
    expect(
      screen.getByRole("link", { name: "Contact Support" }),
    ).toHaveAttribute("href", "/support");
  });

  it("says an account the API never pays can't take payout details, with nothing to retry", async () => {
    resolveBank.mockRejectedValue(
      new ApiError(
        "forbidden",
        "Payout details can't be added to this account.",
        403,
        { reason: "payouts_unavailable" },
      ),
    );
    render(<PayoutAccountPane />);
    await fill();
    for (let attempt = 1; attempt <= 3; attempt += 1) {
      const button = screen.queryByRole("button", { name: "Continue" });
      if (button) await userEvent.click(button);
    }
    expect(await screen.findByTestId("resolution-error")).toHaveTextContent(
      "Payout details can't be added to this account.",
    );
    expect(resolveBank).toHaveBeenCalledTimes(1);
    for (const name of ["Try Again", "Continue", "Confirm Account"]) {
      expect(screen.queryByRole("button", { name })).not.toBeInTheDocument();
    }
    expect(
      screen.queryByRole("link", { name: "Contact Support" }),
    ).not.toBeInTheDocument();
    expect(screen.getByLabelText("Account Number")).toBeDisabled();
  });

  it("offers the API's banks for the profile's country", async () => {
    render(<PayoutAccountPane />);
    await userEvent.click(await screen.findByLabelText("Bank"));
    expect(
      await screen.findByRole("option", { name: "Guaranty Trust Bank" }),
    ).toBeInTheDocument();
    expect(banks).toHaveBeenCalledTimes(1);
  });

  it("asks for the country when the profile names none, with no bank list", async () => {
    banks.mockResolvedValue({ country: "", available: false, items: [] });
    render(<PayoutAccountPane />);
    expect(
      await screen.findByText("Add your country to set up payouts"),
    ).toBeInTheDocument();
    expect(screen.queryByLabelText("Bank")).not.toBeInTheDocument();
    expect(screen.queryByLabelText("Account Number")).not.toBeInTheDocument();
    await userEvent.click(
      screen.getByRole("button", { name: "Edit Location" }),
    );
    expect(push).toHaveBeenCalledWith(
      "/dashboard/settings/location?next=/dashboard/designer/onboarding",
    );
  });

  it("says payouts don't reach a country yet instead of a form that can't submit", async () => {
    banks.mockResolvedValue({ country: "GH", available: false, items: [] });
    render(<PayoutAccountPane />);
    expect(
      await screen.findByText("Payouts aren’t available in Ghana yet"),
    ).toBeInTheDocument();
    expect(screen.queryByLabelText("Bank")).not.toBeInTheDocument();
    expect(
      screen.queryByRole("button", { name: "Continue" }),
    ).not.toBeInTheDocument();
  });

  it("sends a customer to Become a Designer", async () => {
    account = baseAccount();
    render(<PayoutAccountPane />);
    await userEvent.click(
      screen.getByRole("button", { name: "Become a Designer" }),
    );
    expect(push).toHaveBeenCalledWith("/dashboard/settings/designer");
  });

  describe("Stripe Connect route", () => {
    const US = { country: "US", available: false, route: "stripe", items: [] };
    const account = (connect: { state: string; due: string[] }) => ({
      kyc_state: "pending",
      route: "stripe",
      connect,
    });

    it("shows no bank form and offers Stripe setup where Paystack does not pay", async () => {
      banks.mockResolvedValue(US);
      payoutAccount.mockResolvedValue(account({ state: "none", due: [] }));
      render(<PayoutAccountPane />);
      expect(await screen.findByTestId("connect-status")).toHaveTextContent(
        "Not set up · United States",
      );
      expect(screen.queryByLabelText("Account Number")).not.toBeInTheDocument();
      expect(
        screen.getByRole("button", { name: "Set Up Payouts" }),
      ).toBeInTheDocument();
    });

    it("names each status and its action", async () => {
      banks.mockResolvedValue(US);
      for (const [state, text, action] of [
        ["pending", "Pending", "Continue Setup"],
        ["needs_info", "Needs more information", "Update Details"],
      ] as const) {
        payoutAccount.mockResolvedValue(account({ state, due: [] }));
        const { unmount } = render(<PayoutAccountPane />);
        expect(await screen.findByTestId("connect-status")).toHaveTextContent(
          text,
        );
        expect(
          screen.getByRole("button", { name: action }),
        ).toBeInTheDocument();
        unmount();
      }
      payoutAccount.mockResolvedValue(account({ state: "active", due: [] }));
      render(<PayoutAccountPane />);
      expect(await screen.findByTestId("connect-status")).toHaveTextContent(
        "Active",
      );
      expect(
        screen.queryByRole("button", { name: /Setup|Details/ }),
      ).not.toBeInTheDocument();
      await userEvent.click(screen.getByRole("button", { name: "Done" }));
      expect(push).toHaveBeenCalledWith("/dashboard/earnings");
    });

    it("opens the Stripe dashboard once an account exists, never before", async () => {
      banks.mockResolvedValue(US);
      payoutAccount.mockResolvedValue(account({ state: "none", due: [] }));
      const view = render(<PayoutAccountPane />);
      await screen.findByRole("button", { name: "Set Up Payouts" });
      expect(
        screen.queryByRole("button", { name: "Open Stripe Dashboard" }),
      ).not.toBeInTheDocument();
      view.unmount();

      payoutAccount.mockResolvedValue(account({ state: "active", due: [] }));
      connectDashboard.mockRejectedValue(
        new ApiError(
          "dashboard_unavailable",
          "Finish setting up payouts.",
          409,
        ),
      );
      render(<PayoutAccountPane />);
      await userEvent.click(
        await screen.findByRole("button", { name: "Open Stripe Dashboard" }),
      );
      expect(connectDashboard).toHaveBeenCalledTimes(1);
      expect(await screen.findByRole("alert")).toHaveTextContent(
        "Finish setting up payouts.",
      );
    });

    it("says so when Stripe cannot be opened", async () => {
      banks.mockResolvedValue(US);
      payoutAccount.mockResolvedValue(account({ state: "none", due: [] }));
      connectOnboarding.mockRejectedValue(
        new ApiError(
          "provider_unavailable",
          "Stripe could not be reached.",
          502,
        ),
      );
      render(<PayoutAccountPane />);
      await userEvent.click(
        await screen.findByRole("button", { name: "Set Up Payouts" }),
      );
      expect(await screen.findByRole("alert")).toHaveTextContent(
        "Stripe could not be reached.",
      );
      expect(connectOnboarding).toHaveBeenCalledTimes(1);
    });
  });
});
