import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { afterEach, describe, expect, it, vi } from "vitest";
import { ApiError } from "@/lib/api";
import { ordersRepo } from "@/models/repositories/orders-repo";
import { ShippingVarianceView } from "./ShippingVarianceView";

afterEach(() => vi.restoreAllMocks());

const row = {
  request_id: "r1",
  order_number: "APR-1033",
  currency: "NGN",
  paid_cents: 15_600_000,
  label_cents: 31_200_000,
  variance_cents: 15_600_000,
  at: "2026-12-09T14:41:00Z",
};

describe("ShippingVarianceView", () => {
  it("draws a skeleton, then the net cost and each label", async () => {
    vi.spyOn(ordersRepo, "shippingVariance").mockResolvedValue({
      items: [
        row,
        {
          ...row,
          request_id: "r2",
          order_number: "APR-1040",
          variance_cents: -2_000_000,
        },
      ],
      totals: { NGN: 13_600_000 },
    });
    render(<ShippingVarianceView />);
    expect(screen.getByTestId("variance-skeleton")).toBeInTheDocument();
    expect(await screen.findAllByTestId("variance-row")).toHaveLength(2);
    expect(screen.getByTestId("variance-totals")).toHaveTextContent(
      /Net cost.*₦136,000/,
    );
    expect(screen.getByText("Order APR-1033")).toBeInTheDocument();
  });

  it("says so when every label cost what was paid", async () => {
    vi.spyOn(ordersRepo, "shippingVariance").mockResolvedValue({
      items: [],
      totals: {},
    });
    render(<ShippingVarianceView />);
    expect(await screen.findByText("No variance")).toBeInTheDocument();
  });

  it("is closed to anyone but staff", async () => {
    vi.spyOn(ordersRepo, "shippingVariance").mockRejectedValue(
      new ApiError("forbidden", "x", 403),
    );
    render(<ShippingVarianceView />);
    expect(await screen.findByText("Staff only")).toBeInTheDocument();
  });

  it("offers Try Again after a failure", async () => {
    const spy = vi
      .spyOn(ordersRepo, "shippingVariance")
      .mockRejectedValueOnce(new ApiError("boom", "x", 500))
      .mockResolvedValue({ items: [], totals: {} });
    render(<ShippingVarianceView />);
    await userEvent.click(
      await screen.findByRole("button", { name: "Try Again" }),
    );
    expect(await screen.findByText("No variance")).toBeInTheDocument();
    expect(spy).toHaveBeenCalledTimes(2);
  });
});
