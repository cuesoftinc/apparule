// Earnings pane (B9, C14): every state of the Figma set.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { Earnings } from "@/models";
import { baseAccount, push } from "./settings-test-utils";

const useEarningsMock = vi.fn();
let account = baseAccount({ designer: { enabled: true, kyc_complete: true } });
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({ status: "signed_in", account }),
}));
vi.mock("@/controllers/use-earnings", () => ({
  useEarnings: (...a: unknown[]) => useEarningsMock(...a),
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, replace: vi.fn(), back: vi.fn() }),
}));

import { EarningsPane } from "./EarningsPane";

const earnings: Earnings = {
  balance_cents: 24_500_000,
  pending_cents: 9_800_000,
  currency: "NGN",
  transactions: [
    {
      id: "p1",
      kind: "payout",
      amount_cents: 18_000_000,
      currency: "NGN",
      order_number: "#APR-1039",
      provider_ref: "PSTK-TRF-88231",
      created_at: "2026-12-03T10:00:00Z",
      label: "Payout to GTBank ••6789",
      request_id: "req-1",
    },
    {
      id: "h1",
      kind: "escrow_held",
      amount_cents: 9_800_000,
      currency: "NGN",
      order_number: "#APR-1039",
      provider_ref: null,
      created_at: "2026-12-01T10:00:00Z",
      label: "Agbada and Gele Set · held in escrow",
      request_id: "req-1",
    },
    {
      id: "f1",
      kind: "fee_line",
      amount_cents: -980_000,
      currency: "NGN",
      order_number: "#APR-1039",
      provider_ref: null,
      created_at: "2026-12-01T10:00:00Z",
      label: "Apparule fee 10%",
    },
  ],
};

const verified = {
  provider_ref: "x",
  bank_name: "GTBank",
  account_last4: "6789",
  kyc_state: "verified",
};

function result(overrides: Record<string, unknown> = {}) {
  return {
    earnings,
    loading: false,
    error: null,
    errorCode: null,
    payoutAccount: verified,
    reload: vi.fn(),
    ...overrides,
  };
}

beforeEach(() => {
  push.mockReset();
  account = baseAccount({ designer: { enabled: true, kyc_complete: true } });
  useEarningsMock.mockReset();
  useEarningsMock.mockReturnValue(result());
});

describe("EarningsPane", () => {
  it("shows Available and Pending with naira symbols", () => {
    render(<EarningsPane />);
    expect(screen.getByTestId("balance-card")).toHaveTextContent(
      "Available₦245,000",
    );
    expect(screen.getByTestId("pending-card")).toHaveTextContent(
      "Pending₦98,000Held until the shopper receives the order",
    );
    expect(screen.queryByTestId("frozen-note")).not.toBeInTheDocument();
    expect(screen.getByTestId("payout-status-chip")).toHaveTextContent(
      "GTBank ••6789 Verified",
    );
  });

  it("names the money frozen by a dispute and the date a shipped order releases", () => {
    useEarningsMock.mockReturnValue(
      result({
        earnings: {
          ...earnings,
          frozen_cents: 4_500_000,
          transactions: [
            {
              id: "h2",
              kind: "escrow_held",
              amount_cents: 1_000_000,
              currency: "NGN",
              order_number: "#APR-1040",
              provider_ref: null,
              created_at: "2026-12-01T10:00:00Z",
              release_at: "2026-12-20T10:00:00Z",
            },
            {
              id: "z1",
              kind: "escrow_frozen",
              amount_cents: 4_500_000,
              currency: "NGN",
              order_number: "#APR-1041",
              provider_ref: null,
              created_at: "2026-12-02T10:00:00Z",
            },
          ],
        },
      }),
    );
    render(<EarningsPane />);
    expect(screen.getByTestId("frozen-note")).toHaveTextContent(
      "₦45,000 is frozen while support settles a dispute.",
    );
    const rows = screen.getAllByRole("listitem");
    const text = rows.map((row) => row.textContent);
    expect(text.some((t) => t?.includes("Frozen during a dispute"))).toBe(true);
    const held = rows.find((row) => row.dataset.kind === "escrow_held");
    expect(held).toHaveTextContent("Held until delivery");
    expect(held).toHaveTextContent("Releases 20 Dec 2026");
  });

  it("lists transactions with dates, refs and signed amounts", () => {
    render(<EarningsPane />);
    const rows = screen.getAllByRole("listitem");
    expect(rows).toHaveLength(3);
    expect(rows[0]).toHaveTextContent("Payout to GTBank ••6789");
    expect(rows[0]).toHaveTextContent("3 Dec 2026 · Paystack PSK-88231");
    expect(rows[0]).toHaveTextContent("₦180,000");
    expect(rows[1]).toHaveTextContent("1 Dec 2026 · Order APR-1039");
    expect(rows[2]).toHaveTextContent("−₦9,800");
    expect(
      screen.getAllByRole("link", { name: /Order|Payout|Agbada/ })[0],
    ).toHaveAttribute("href", "/dashboard/orders/req-1");
    expect(screen.queryByText(/NGN|GBP|USD/)).not.toBeInTheDocument();
  });

  it("shows the empty state with zero balances", () => {
    useEarningsMock.mockReturnValue(
      result({
        earnings: {
          ...earnings,
          balance_cents: 0,
          pending_cents: 0,
          transactions: [],
        },
      }),
    );
    render(<EarningsPane />);
    expect(screen.getByTestId("earnings-empty")).toHaveTextContent(
      "No earnings yetWhen a customer pays for an outfit, it shows here.",
    );
    expect(screen.getByTestId("balance-card")).toHaveTextContent("₦0");
  });

  it("shows the KYC-lapse banner and a Verify Now link to the payout pane", () => {
    useEarningsMock.mockReturnValue(
      result({ payoutAccount: { ...verified, kyc_state: "lapsed" } }),
    );
    render(<EarningsPane />);
    expect(screen.getByTestId("kyc-lapse-banner")).toHaveTextContent(
      "Verify your payout account again. New requests are paused and payouts wait until you do.",
    );
    expect(screen.getByTestId("payout-status-chip")).toHaveTextContent(
      "Payout Account Needs Checking",
    );
    expect(screen.getByRole("link", { name: "Verify Now" })).toHaveAttribute(
      "href",
      "/dashboard/settings/payout",
    );
  });

  it("offers Add Payout Account when none is attached", () => {
    useEarningsMock.mockReturnValue(
      result({
        payoutAccount: {
          provider_ref: null,
          bank_name: null,
          account_last4: null,
          kyc_state: "none",
        },
      }),
    );
    render(<EarningsPane />);
    expect(
      screen.getByRole("link", { name: "Add Payout Account" }),
    ).toHaveAttribute("href", "/dashboard/settings/payout");
  });

  it("offers no payout setup to an account the API never pays", () => {
    account = baseAccount({
      designer: {
        enabled: true,
        kyc_complete: false,
        payouts_available: false,
      },
    });
    useEarningsMock.mockReturnValue(
      result({
        earnings: {
          ...earnings,
          balance_cents: 0,
          pending_cents: 0,
          transactions: [],
        },
        payoutAccount: {
          provider_ref: null,
          bank_name: null,
          account_last4: null,
          kyc_state: "none",
        },
      }),
    );
    render(<EarningsPane />);
    expect(
      screen.queryByRole("link", { name: "Add Payout Account" }),
    ).not.toBeInTheDocument();
    expect(screen.getByTestId("payouts-unavailable")).toHaveTextContent(
      "Payouts aren't available on this account, so its looks don't take requests.",
    );
    expect(screen.getByTestId("earnings-empty")).toHaveTextContent(
      "This account doesn't take requests, so no payments will show here.",
    );
    expect(screen.queryByText(/When a customer pays/)).toBeNull();
  });

  it("shows the loading skeleton", () => {
    useEarningsMock.mockReturnValue(result({ earnings: null, loading: true }));
    render(<EarningsPane />);
    expect(screen.getByRole("status", { name: "Loading" })).toBeInTheDocument();
  });

  it("shows one Try Again on an error and reloads", async () => {
    const reload = vi.fn();
    useEarningsMock.mockReturnValue(
      result({ earnings: null, error: "boom", reload }),
    );
    render(<EarningsPane />);
    expect(screen.getByText("Couldn't load earnings")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(reload).toHaveBeenCalledTimes(1);
  });

  it("sends a customer to Become a Designer (no access)", async () => {
    account = baseAccount();
    useEarningsMock.mockReturnValue(
      result({
        earnings: null,
        error: "x",
        errorCode: "designer_profile_required",
      }),
    );
    render(<EarningsPane />);
    await userEvent.click(
      screen.getByRole("button", { name: "Become a Designer" }),
    );
    expect(push).toHaveBeenCalledWith("/dashboard/settings/designer");
    expect(useEarningsMock).toHaveBeenCalledWith(null);
  });

  it("shows the Stripe route's status and its action instead of a bank", () => {
    for (const [state, chip, link] of [
      ["none", "Stripe Payouts Not Set Up", "Set Up Payouts"],
      ["pending", "Stripe Payouts Pending", "Continue Setup"],
      ["needs_info", "Stripe Needs More Information", "Update Details"],
    ] as const) {
      useEarningsMock.mockReturnValue(
        result({
          payoutAccount: {
            ...verified,
            provider_ref: null,
            kyc_state: "pending",
          },
          payoutRoute: "stripe",
          connect: { state, due: [] },
        }),
      );
      const { unmount } = render(<EarningsPane />);
      expect(screen.getByTestId("payout-status-chip")).toHaveTextContent(chip);
      expect(screen.getByRole("link", { name: link })).toHaveAttribute(
        "href",
        "/dashboard/settings/payout",
      );
      expect(screen.queryByText("Add Payout Account")).not.toBeInTheDocument();
      unmount();
    }
    useEarningsMock.mockReturnValue(
      result({
        payoutRoute: "stripe",
        connect: { state: "active", due: [] },
      }),
    );
    render(<EarningsPane />);
    expect(screen.getByTestId("payout-status-chip")).toHaveTextContent(
      "Stripe Payouts Active",
    );
    expect(screen.queryByRole("link", { name: /Setup|Details/ })).toBeNull();
  });
});
