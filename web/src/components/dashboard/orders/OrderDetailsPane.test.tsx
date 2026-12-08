// Order details (Figma Web 06 · Order Detail · Details).
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { orderApi, orderAt, push } from "./pane-test-utils";

const useOrderMock = vi.fn();
vi.mock("@/controllers/use-orders", () => ({
  useOrder: (...a: unknown[]) => useOrderMock(...a),
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back: vi.fn(), replace: vi.fn() }),
}));

import { OrderDetailsPane } from "./OrderDetailsPane";

const measurements = [
  "shoulder",
  "bust",
  "waist",
  "hip",
  "sleeve",
  "inseam",
].map((name, i) => ({ name, value_cm: 38.1 + i }));

function show(overrides = {}) {
  const order = orderAt("in_progress", overrides);
  order.snapshot = {
    ...order.snapshot,
    values: { ...order.snapshot.values, measurements },
  };
  useOrderMock.mockReturnValue(orderApi(order));
  render(<OrderDetailsPane orderId="req-1" />);
}

describe("OrderDetailsPane", () => {
  beforeEach(() => {
    useOrderMock.mockReset();
    push.mockReset();
  });

  it("draws the snapshot, the delivery address and the notes", () => {
    show({ notes: "Slightly longer sleeves, please" });
    expect(screen.getByText("Snapshot · 6 values")).toBeInTheDocument();
    expect(screen.getByText("Delivery")).toBeInTheDocument();
    expect(screen.getByText("Kiki Adeyemi")).toBeInTheDocument();
    expect(screen.getByText("14 Adeola Odeku St, Lagos")).toBeInTheDocument();
    expect(
      screen.getByText("Slightly longer sleeves, please"),
    ).toBeInTheDocument();
  });

  it("values show in inches and centimetres, four of them until opened", async () => {
    show();
    const values = screen.getByTestId("snapshot-values");
    expect(values.querySelectorAll("li")).toHaveLength(4);
    expect(values).toHaveTextContent("15.0 in · 38.1 cm");
    await userEvent.click(screen.getByTestId("snapshot-row"));
    expect(values.querySelectorAll("li")).toHaveLength(6);
  });

  it("shows the empty row, never a date or a method, once the copy is erased", () => {
    const order = orderAt("delivered");
    order.snapshot = { ...order.snapshot, values: { measurements: [] } };
    useOrderMock.mockReturnValue(orderApi(order));
    render(<OrderDetailsPane orderId="req-1" />);
    const row = screen.getByTestId("snapshot-row");
    expect(row).toHaveTextContent(
      "No measurementsThis order’s measurement snapshot was deleted.",
    );
    expect(screen.queryByTestId("snapshot-values")).toBeNull();
    expect(screen.queryByText(/Snapshot ·/)).toBeNull();
    expect(screen.getByTestId("order-details")).not.toHaveTextContent(
      /0001|Invalid Date|values/,
    );
  });

  it("leaves out the notes, tracking and dispute rows an order does not have", () => {
    show({ notes: "" });
    expect(screen.queryByText("Notes")).toBeNull();
    expect(screen.queryByText("Tracking")).toBeNull();
    expect(screen.queryByText("Dispute")).toBeNull();
  });

  it("shows tracking and a dispute when the order has them", () => {
    show({
      tracking: "GIG-0001",
      dispute: { reason: "size_wrong", detail: "Sleeves are short" },
    });
    expect(screen.getByText("GIG-0001")).toBeInTheDocument();
    expect(
      screen.getByText(
        /Outfit does not match my measurements · Sleeves are short/,
      ),
    ).toBeInTheDocument();
  });

  it("the back arrow returns to the order", async () => {
    show();
    await userEvent.click(
      screen.getByRole("button", { name: "Back to order" }),
    );
    expect(push).toHaveBeenCalledWith("/dashboard/orders/req-1");
  });
});
