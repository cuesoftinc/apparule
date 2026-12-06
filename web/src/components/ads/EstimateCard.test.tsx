import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { EstimateCard } from "./EstimateCard";
import { fixtureEstimate } from "./fixtures";

describe("EstimateCard", () => {
  it("shows reach, impressions and the total with the rate it is worked out at", () => {
    render(
      <EstimateCard
        state={{ status: "ready", estimate: fixtureEstimate }}
        currency="NGN"
        budgetMinor={1_250_000}
        cpmMinor={250_000}
      />,
    );
    expect(screen.getByText("1.0k")).toBeInTheDocument();
    expect(screen.getByText("5k")).toBeInTheDocument();
    expect(screen.getByText("₦12,500")).toBeInTheDocument();
    expect(
      screen.getByText("5k impressions at ₦2,500 per 1,000."),
    ).toBeInTheDocument();
  });

  it("a reach under 1,000 reads Under 1,000, never a number", () => {
    render(
      <EstimateCard
        state={{
          status: "ready",
          estimate: { ...fixtureEstimate, reach: { under: 1000 } },
        }}
        currency="NGN"
        budgetMinor={1_250_000}
      />,
    );
    expect(screen.getByText("Under 1,000")).toBeInTheDocument();
  });

  it("works out nothing while estimating and says so to a screen reader", () => {
    render(
      <EstimateCard
        state={{ status: "loading" }}
        currency="NGN"
        budgetMinor={1}
      />,
    );
    expect(
      screen.getByRole("status", { name: "Estimating" }),
    ).toBeInTheDocument();
    expect(screen.queryByText("Reach")).not.toBeInTheDocument();
  });

  it("a budget under the minimum shows zeros and the least it needs", () => {
    render(
      <EstimateCard
        state={{ status: "too_low", minBudgetMinor: 1_250_000 }}
        currency="NGN"
        budgetMinor={500_000}
        extending
      />,
    );
    expect(screen.getAllByText("0")).toHaveLength(2);
    expect(screen.getByText("₦5,000")).toBeInTheDocument();
    expect(
      screen.getByText("Add at least ₦12,500 to extend your ad."),
    ).toBeInTheDocument();
  });

  it("a failed estimate offers to try again", async () => {
    const retry = vi.fn();
    render(
      <EstimateCard
        state={{ status: "error" }}
        currency="NGN"
        budgetMinor={1_250_000}
        onRetry={retry}
      />,
    );
    await userEvent.click(screen.getByRole("button", { name: "Try again" }));
    expect(retry).toHaveBeenCalledOnce();
  });
});
