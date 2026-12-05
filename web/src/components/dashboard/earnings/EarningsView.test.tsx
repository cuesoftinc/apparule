// B9 earnings — a ledger in USD and CAD reads US$ and CA$ on the cards and rows (C60).
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import { fixtureEarnings } from "@/components/ui/fixtures";

const useEarningsMock = vi.fn();
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({
    status: "signed_in",
    account: { username: "amara.designs", designer: { enabled: true } },
  }),
}));
vi.mock("@/controllers/use-earnings", () => ({
  useEarnings: (...a: unknown[]) => useEarningsMock(...a),
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push: vi.fn(), back: vi.fn(), replace: vi.fn() }),
}));

import { EarningsView } from "./EarningsView";

function show(currency: string, entryCurrencies: string[]) {
  const [first, ...rest] = fixtureEarnings.transactions;
  useEarningsMock.mockReturnValue({
    earnings: {
      ...fixtureEarnings,
      currency,
      transactions: entryCurrencies.map((c, i) => ({
        ...(i === 0 ? first : rest[0]),
        id: `t${i}`,
        currency: c,
        amount_cents: 8_500,
      })),
    },
    loading: false,
    error: null,
    errorCode: null,
    payoutAccount: null,
    reload: vi.fn(),
  });
  render(<EarningsView />);
}

describe("EarningsView currency symbols (C60)", () => {
  beforeEach(() => useEarningsMock.mockReset());

  it("writes US$ and CA$ when the ledger mixes two dollar currencies", () => {
    show("USD", ["USD", "CAD"]);
    expect(screen.getByTestId("balance-card")).toHaveTextContent("US$55,800");
    expect(screen.getByText("+US$85")).toBeInTheDocument();
    expect(screen.getByText("+CA$85")).toBeInTheDocument();
  });

  it("keeps a bare $ when one dollar currency is on the screen", () => {
    show("USD", ["USD", "GBP"]);
    expect(screen.getByTestId("balance-card")).toHaveTextContent("$55,800");
    expect(screen.getByText("+$85")).toBeInTheDocument();
    expect(screen.getByText("+£85")).toBeInTheDocument();
  });
});
