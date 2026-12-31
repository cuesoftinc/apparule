// Order details (Figma Web 06 · Order Detail · Details).
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { orderApi, orderAt, push } from "./pane-test-utils";

const useOrderMock = vi.fn();
let viewer = "kiki.adeyemi";
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({
    status: "signed_in",
    account: { username: viewer, designer: { enabled: true } },
  }),
}));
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
    viewer = "kiki.adeyemi";
  });

  it("draws the snapshot, the delivery address and the notes", () => {
    show({ notes: "Slightly longer sleeves, please" });
    expect(screen.getByText("Snapshot · 6 values")).toBeInTheDocument();
    expect(screen.getByText("Delivery")).toBeInTheDocument();
    expect(screen.getByText("Kiki Adeyemi")).toBeInTheDocument();
    expect(
      screen.getByText("14 Adeola Odeku St, Lagos, Lagos, Nigeria"),
    ).toBeInTheDocument();
    expect(screen.getByTestId("delivery-row")).toHaveTextContent(
      "+2348012345678",
    );
    expect(screen.getByTestId("budget-row")).toHaveTextContent("₦50,000");
    expect(screen.getByTestId("snapshot-row")).not.toHaveTextContent(
      "mediapipe_2d_v2",
    );
    expect(
      screen.getByText("Slightly longer sleeves, please"),
    ).toBeInTheDocument();
  });

  it("photo readings carry the note to confirm them, typed ones say so", () => {
    const order = orderAt("in_progress");
    order.snapshot.values = {
      method: "mediapipe_2d_v2",
      measurements: [
        { name: "shoulder", value_cm: 33, source: "pipeline" },
        { name: "waist", value_cm: 80, source: "manual_correction" },
      ],
    };
    useOrderMock.mockReturnValue(orderApi(order));
    const { rerender } = render(<OrderDetailsPane orderId="req-1" />);
    expect(screen.getByTestId("photo-estimate")).toHaveTextContent(
      "Estimated from a photo. Confirm with a tape.",
    );
    const [shoulder, waist] = screen
      .getByTestId("snapshot-values")
      .querySelectorAll("li");
    expect(shoulder).not.toHaveTextContent("Manual");
    expect(waist).toHaveTextContent("Manual");

    // An order from before the list was recorded claims nothing.
    expect(screen.queryByTestId("snapshot-missing")).toBeNull();

    order.snapshot.values.method = "manual";
    order.snapshot.values.measurements = [{ name: "waist", value_cm: 80 }];
    order.snapshot.values.missing = ["shoulder", "gown_length"];
    rerender(<OrderDetailsPane orderId="req-1" />);
    expect(screen.queryByTestId("photo-estimate")).toBeNull();
    expect(screen.getByTestId("snapshot-missing")).toHaveTextContent(
      "Not measured yet: Shoulder, Gown length.",
    );
  });

  it("asks the tailor of an earlier order to confirm before cutting, and its buyer nothing more", () => {
    const order = orderAt("paid");
    order.snapshot.values = {
      method: "mediapipe_2d_v2",
      confirm_before_cut: true,
      measurements: [{ name: "shoulder", value_cm: 33, less_certain: true }],
    };
    useOrderMock.mockReturnValue(orderApi(order));
    const { unmount } = render(<OrderDetailsPane orderId="req-1" />);
    expect(screen.getByTestId("less-certain-note")).toHaveTextContent(
      "This one is less certain. You may want to confirm it.",
    );
    unmount();
    viewer = "amara.designs";
    render(<OrderDetailsPane orderId="req-1" />);
    expect(screen.getByTestId("less-certain-note")).toHaveTextContent(
      "Please confirm this one with your customer before you cut.",
    );
  });

  it("values show in inches and centimetres, every one of them", () => {
    show();
    const values = screen.getByTestId("snapshot-values");
    expect(values.querySelectorAll("li")).toHaveLength(6);
    expect(values).toHaveTextContent("15.0 in · 38.1 cm");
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
    expect(screen.queryByTestId("accuracy-disclaimer")).toBeNull();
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

describe("OrderDetailsPane shipping edits", () => {
  const shipping = {
    ship_from: {},
    ship_to: {},
    parcel: {
      garment_type: "dress",
      weight_g: 600,
      length_cm: 40,
      width_cm: 30,
      height_cm: 8,
    },
    customs: [
      {
        description: "Ankara dress",
        hs_code: "620442",
        origin_country: "NG",
        quantity: 1,
        declared_cents: 4_000_000,
      },
    ],
    international: true,
    currency: "NGN",
    rates: [],
    selected: null,
    duties_payer: "buyer_at_delivery",
    duties_note: "Not in this price.",
    carrier: null,
    tracking_number: null,
    status: "selected",
    events: [],
  };
  beforeEach(() => {
    useOrderMock.mockReset();
    push.mockReset();
  });

  it("lets the designer open the parcel and customs editors, with their help", async () => {
    viewer = "amara.designs";
    const order = orderAt("in_progress", { shipping } as never);
    useOrderMock.mockReturnValue(orderApi(order));
    render(<OrderDetailsPane orderId="req-1" />);
    await userEvent.click(screen.getByTestId("parcel-row"));
    expect(
      await screen.findByText("Packed, between 50 and 30 000 grams."),
    ).toBeInTheDocument();
  });

  it("opens the customs editor from a customs line", async () => {
    viewer = "amara.designs";
    const order = orderAt("in_progress", { shipping } as never);
    useOrderMock.mockReturnValue(orderApi(order));
    render(<OrderDetailsPane orderId="req-1" />);
    await userEvent.click(screen.getByTestId("customs-row"));
    expect(
      await screen.findByText(/Six, eight or ten digits/),
    ).toBeInTheDocument();
  });

  it("gives the shopper no editor", async () => {
    viewer = "kiki.adeyemi";
    const order = orderAt("in_progress", { shipping } as never);
    useOrderMock.mockReturnValue(orderApi(order));
    render(<OrderDetailsPane orderId="req-1" />);
    expect(screen.getByTestId("parcel-row")).not.toHaveTextContent(
      "tap to edit",
    );
    await userEvent.click(screen.getByTestId("parcel-row"));
    expect(
      screen.queryByText("Packed, between 50 and 30 000 grams."),
    ).not.toBeInTheDocument();
  });

  it("closes the editors once the label is bought", () => {
    viewer = "amara.designs";
    const order = orderAt("shipped", {
      shipping: { ...shipping, status: "in_transit" },
    } as never);
    useOrderMock.mockReturnValue(orderApi(order));
    render(<OrderDetailsPane orderId="req-1" />);
    expect(screen.getByTestId("parcel-row")).not.toHaveTextContent(
      "tap to edit",
    );
  });
});
