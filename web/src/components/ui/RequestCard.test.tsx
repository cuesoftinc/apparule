import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { RequestCard } from "./RequestCard";
import { fixtureOrder } from "./fixtures";

describe("RequestCard (Figma Order Card)", () => {
  it("renders the title, counterparty line, badge and price", () => {
    render(<RequestCard order={fixtureOrder} role="customer" />);
    expect(screen.getByText(/Designer · amara.designs/)).toBeInTheDocument();
    expect(screen.getByText("In Progress")).toBeInTheDocument();
    expect(screen.getByText("₦45,000")).toBeInTheDocument();
  });

  it("the designer sees the customer", () => {
    render(<RequestCard order={fixtureOrder} role="designer" />);
    expect(screen.getByText(/Customer · kiki.adeyemi/)).toBeInTheDocument();
  });

  it("falls back to the budget, then to quote on request", () => {
    const { rerender } = render(
      <RequestCard
        order={{ ...fixtureOrder, status: "requested", quote_cents: null }}
        role="designer"
      />,
    );
    expect(screen.getByText("₦50,000")).toBeInTheDocument();
    rerender(
      <RequestCard
        order={{
          ...fixtureOrder,
          status: "requested",
          quote_cents: null,
          budget_cents: null,
        }}
        role="designer"
      />,
    );
    expect(screen.getByText("Quote on request")).toBeInTheDocument();
  });

  it("is one link to the order when given an href", () => {
    render(
      <RequestCard
        order={fixtureOrder}
        role="customer"
        href="/dashboard/orders/ord-1"
      />,
    );
    expect(
      screen.getByRole("link", { name: /Order APR-1042/ }),
    ).toHaveAttribute("href", "/dashboard/orders/ord-1");
  });
  it("marks the order open beside the list, from 880", () => {
    render(
      <RequestCard
        order={fixtureOrder}
        role="customer"
        href="/dashboard/orders/ord-1"
        selected
      />,
    );
    const link = screen.getByRole("link", { name: /Order APR-1042/ });
    expect(link).toHaveAttribute("aria-current", "true");
    expect(link.className).toContain("min-[880px]:bg-accent-tint");
  });
});
