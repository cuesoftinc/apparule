// B3 orders list — amounts in two currencies that share a symbol read US$ and
// CA$ (C60); a list with one dollar currency keeps a bare $.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import type { CommissionRequest } from "@/models";
import { fixtureOrder } from "@/components/ui/fixtures";

const useOrdersMock = vi.fn();
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({
    status: "signed_in",
    account: { designer: { enabled: false } },
  }),
}));
vi.mock("@/controllers/use-orders", () => ({
  useOrders: (...a: unknown[]) => useOrdersMock(...a),
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push: vi.fn(), back: vi.fn(), replace: vi.fn() }),
}));

import { OrdersView } from "./OrdersView";

const order = (
  id: string,
  currency: string,
  quote: number | null,
  overrides: Partial<CommissionRequest> = {},
): CommissionRequest => ({
  ...fixtureOrder,
  id,
  order_number: `APR-${id}`,
  currency,
  quote_cents: quote,
  budget_cents: null,
  ...overrides,
});

function show(orders: CommissionRequest[]) {
  useOrdersMock.mockReturnValue({
    orders,
    loading: false,
    error: null,
    reload: vi.fn(),
  });
  render(<OrdersView />);
}

describe("OrdersView currency symbols (C60)", () => {
  beforeEach(() => useOrdersMock.mockReset());

  it("writes US$ and CA$ when two dollar currencies share the list", () => {
    show([order("1", "USD", 8_500), order("2", "CAD", 12_000)]);
    expect(screen.getByText("US$85")).toBeInTheDocument();
    expect(screen.getByText("CA$120")).toBeInTheDocument();
    expect(screen.queryByText("$85")).toBeNull();
  });

  it("keeps a bare $ when the list holds one dollar currency", () => {
    show([order("1", "USD", 8_500), order("2", "GBP", 12_000)]);
    expect(screen.getByText("$85")).toBeInTheDocument();
    expect(screen.getByText("£120")).toBeInTheDocument();
  });

  it("an order with no amount does not count toward the clash", () => {
    show([
      order("1", "USD", 8_500),
      order("2", "CAD", null, { budget_cents: null }),
    ]);
    expect(screen.getByText("$85")).toBeInTheDocument();
  });
});
