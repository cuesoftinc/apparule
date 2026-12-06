import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { DailyChart } from "./DailyChart";
import { SpendBar } from "./SpendBar";

describe("DailyChart", () => {
  it("draws seven bars Monday first and fills the peak day", () => {
    const { container } = render(
      <DailyChart
        values={[90, 130, 190, 150, 210, 70, 40]}
        dayLabels={["", "", "", "", "Fri 4 Dec", "", ""]}
      />,
    );
    expect(
      screen.getByRole("img", {
        name: "Reach per day, highest 210 people on Fri 4 Dec",
      }),
    ).toBeInTheDocument();
    const peaks = container.querySelectorAll("[data-peak]");
    expect(peaks).toHaveLength(1);
    expect(peaks[0]).toHaveClass("bg-accent");
    expect(screen.getAllByText(/^[MTWFS]$/)).toHaveLength(7);
  });

  it("an empty week draws seven dashes and says there is no reach yet", () => {
    const { container } = render(<DailyChart values={[0, 0, 0, 0, 0, 0, 0]} />);
    expect(
      screen.getByRole("img", { name: "No reach yet" }),
    ).toBeInTheDocument();
    expect(container.querySelectorAll("[data-peak]")).toHaveLength(0);
  });
});

describe("SpendBar", () => {
  it("writes the spend over the budget in the campaign's currency", () => {
    render(
      <SpendBar spentMinor={840_000} budgetMinor={1_250_000} currency="NGN" />,
    );
    expect(screen.getByText(/₦8,400 of ₦12,500 spent/)).toBeInTheDocument();
    expect(screen.getByText("67%")).toBeInTheDocument();
    expect(
      screen.getByRole("progressbar", { name: "Budget spent" }),
    ).toHaveAttribute("aria-valuenow", "67");
  });

  it("a spent budget fills the bar", () => {
    render(
      <SpendBar
        spentMinor={1_250_000}
        budgetMinor={1_250_000}
        currency="NGN"
      />,
    );
    expect(screen.getByText("100%")).toBeInTheDocument();
  });
});
