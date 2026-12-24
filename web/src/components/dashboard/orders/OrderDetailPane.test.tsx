// Order detail (Figma Web 06 · Order Detail): banner, timeline, actions and
// dialogs per state and role; loading, error and no-access panes.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { orderApi, orderAt, push, showToast } from "./pane-test-utils";
import { ApiError } from "@/lib/api";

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
vi.mock("../toast-context", () => ({
  useToasts: () => ({ showToast }),
}));

import { OrderDetailPane } from "./OrderDetailPane";

function show(api: ReturnType<typeof orderApi>) {
  useOrderMock.mockReturnValue(api);
  render(<OrderDetailPane orderId="req-1" />);
  return api;
}

describe("OrderDetailPane", () => {
  beforeEach(() => {
    useOrderMock.mockReset();
    push.mockReset();
    showToast.mockReset();
    viewer = "kiki.adeyemi";
  });

  it("heads the pane with the order number and the summary card", () => {
    show(orderApi(orderAt("in_progress")));
    expect(
      screen.getByRole("heading", { name: "Order APR-1042" }),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("link", { name: /Order APR-1042/ }),
    ).toHaveAttribute("href", "/dashboard/orders/req-1/details");
    expect(screen.getByTestId("order-banner")).toHaveTextContent(
      "amara.designs is making your outfit.",
    );
  });

  it("the timeline keeps the dots done, current and pending", () => {
    show(orderApi(orderAt("in_progress")));
    const rows = within(screen.getByTestId("order-timeline"))
      .getAllByRole("listitem")
      .map((li) => li.firstElementChild?.getAttribute("data-dot"));
    expect(rows).toEqual([
      "done",
      "done",
      "done",
      "current",
      "pending",
      "pending",
    ]);
  });

  it("a delivered order ends on a done dot", () => {
    show(orderApi(orderAt("delivered")));
    const rows = within(screen.getByTestId("order-timeline"))
      .getAllByRole("listitem")
      .map((li) => li.firstElementChild?.getAttribute("data-dot"));
    expect(new Set(rows)).toEqual(new Set(["done"]));
  });

  it("a shipped order the carrier delivered shows its tracking and says when the held payment releases", () => {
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
      customs: [],
      international: true,
      currency: "NGN",
      rates: [],
      selected: null,
      duties_payer: "buyer_at_delivery",
      duties_note: "",
      carrier: "mock",
      tracking_number: "MK1042",
      status: "delivered",
      events: [
        {
          key: "a",
          status: "in_transit",
          description: "x",
          location: "Lagos",
          occurred_at: "2026-12-10T08:00:00Z",
        },
        {
          key: "b",
          status: "delivered",
          description: "y",
          location: "San Francisco",
          occurred_at: "2026-12-12T15:00:00Z",
        },
      ],
    };
    show(
      orderApi(
        orderAt("shipped", {
          shipping,
          auto_release_at: "2026-12-26T15:00:00Z",
        } as never),
      ),
    );
    expect(screen.getByTestId("tracking-timeline")).toHaveTextContent("MK1042");
    const banner = screen.getByTestId("order-banner");
    expect(banner).toHaveTextContent(
      "Your payment is held until you receive your order",
    );
    expect(banner).toHaveTextContent(
      "on Dec 26, 14 days after the carrier delivered it",
    );
  });

  it("the designer opens the label and the invoice once the carrier issued them, and the shopper never sees them", () => {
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
      customs: [],
      international: true,
      currency: "NGN",
      rates: [],
      selected: null,
      duties_payer: "buyer_at_delivery",
      duties_note: "",
      carrier: "DHLExpress",
      tracking_number: "MK1042",
      tracking_url: "https://track.example/MK1042",
      label_url: "https://files.example/label.pdf",
      label_format: "PDF",
      invoice_url: "https://files.example/invoice.pdf",
      status: "label_created",
      events: [],
    };
    viewer = "amara.designs";
    show(orderApi(orderAt("shipped", { shipping } as never)));
    const docs = screen.getByTestId("shipping-documents");
    expect(
      within(docs).getByRole("link", { name: /Download Label/ }),
    ).toHaveAttribute("href", "https://files.example/label.pdf");
    expect(
      within(docs).getByRole("link", { name: "Commercial Invoice" }),
    ).toHaveAttribute("href", "https://files.example/invoice.pdf");
  });

  it("the shopper gets the carrier's tracking link and no documents", () => {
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
      customs: [],
      international: true,
      currency: "NGN",
      rates: [],
      selected: null,
      duties_payer: "buyer_at_delivery",
      duties_note: "",
      carrier: "DHLExpress",
      tracking_number: "MK1042",
      tracking_url: "https://track.example/MK1042",
      status: "label_created",
      events: [],
    };
    show(orderApi(orderAt("shipped", { shipping } as never)));
    expect(
      screen.getByRole("link", { name: "Track on Carrier Site" }),
    ).toHaveAttribute("href", "https://track.example/MK1042");
    expect(screen.queryByTestId("shipping-documents")).not.toBeInTheDocument();
  });

  it("a shipped order with no carrier delivery counts the 14 days from shipping", () => {
    show(orderApi(orderAt("shipped")));
    expect(screen.getByTestId("order-banner")).toHaveTextContent(
      "14 days after shipping",
    );
  });

  it("customer on a quoted order pays with the amount on the button", async () => {
    const api = show(orderApi(orderAt("quoted")));
    await userEvent.click(screen.getByRole("button", { name: "Pay ₦45,000" }));
    expect(api.pay).toHaveBeenCalledOnce();
    expect(
      screen.getByRole("button", { name: "Decline Quote" }),
    ).toBeInTheDocument();
  });

  it("a failed payment says so", async () => {
    const api = orderApi(orderAt("quoted"), {
      pay: vi.fn().mockRejectedValue(new Error("x")),
    });
    show(api);
    await userEvent.click(screen.getByRole("button", { name: "Pay ₦45,000" }));
    expect(showToast).toHaveBeenCalledWith({
      kind: "error",
      message: "Payment failed — try again.",
    });
  });

  it("Message Designer opens the thread", async () => {
    show(orderApi(orderAt("paid")));
    await userEvent.click(
      screen.getByRole("button", { name: "Message Designer" }),
    );
    expect(push).toHaveBeenCalledWith("/dashboard/orders/req-1/thread");
  });

  it("a delivered order offers a review, not a dispute", async () => {
    show(orderApi(orderAt("delivered")));
    expect(
      screen.queryByRole("button", { name: "Open a Dispute" }),
    ).not.toBeInTheDocument();
    await userEvent.click(
      screen.getByRole("button", { name: "Rate This Order" }),
    );
    expect(screen.getByRole("dialog")).toHaveTextContent("Rate This Order");
  });

  it("a reviewed order shows the review and no second review button", () => {
    show(
      orderApi(
        orderAt("delivered", {
          reviewed: true,
          review: {
            id: "rev-1",
            order_id: "req-1",
            rating: 5,
            body: "Perfect fit",
            photos: [],
            reviewer: { username: "kiki.adeyemi", avatar_url: null },
            reply: null,
            post_id: null,
            created_at: new Date().toISOString(),
            mine: true,
            can_reply: false,
          },
        }),
      ),
    );
    expect(screen.getByTestId("order-review")).toHaveTextContent("Perfect fit");
    expect(
      screen.queryByRole("button", { name: "Rate This Order" }),
    ).not.toBeInTheDocument();
  });

  it("confirm delivery asks first, then releases the payout", async () => {
    const api = show(orderApi(orderAt("shipped")));
    await userEvent.click(
      screen.getByRole("button", { name: "Confirm Delivery" }),
    );
    const dialog = screen.getByRole("dialog");
    expect(dialog).toHaveTextContent(/releases the payout/);
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Confirm Delivery" }),
    );
    expect(api.confirmDelivery).toHaveBeenCalledOnce();
  });

  it("cancelling a request asks first", async () => {
    const api = show(orderApi(orderAt("requested")));
    await userEvent.click(
      screen.getByRole("button", { name: "Cancel Request" }),
    );
    await userEvent.click(
      within(screen.getByRole("dialog")).getByRole("button", {
        name: "Cancel Request",
      }),
    );
    expect(api.cancel).toHaveBeenCalledOnce();
  });

  it("a designer declines with a reason: required, then sent with the note", async () => {
    viewer = "amara.designs";
    const api = show(orderApi(orderAt("requested")));
    expect(screen.getByTestId("order-banner")).toHaveTextContent("New request");
    await userEvent.click(screen.getByRole("button", { name: "Decline" }));
    const dialog = screen.getByRole("dialog", { name: "Decline Request" });
    const submit = within(dialog).getByRole("button", {
      name: "Decline Request",
    });
    expect(submit).toBeDisabled();
    await userEvent.click(
      within(dialog).getByRole("combobox", { name: "Decline reason" }),
    );
    await userEvent.click(
      screen.getByRole("option", { name: "Fully booked right now" }),
    );
    await userEvent.type(
      within(dialog).getByLabelText("Note (optional)"),
      "Back in January",
    );
    await userEvent.click(submit);
    expect(api.decline).toHaveBeenCalledWith("workload", "Back in January");
  });

  it("a designer starts work from a paid order", async () => {
    viewer = "amara.designs";
    const api = show(orderApi(orderAt("paid")));
    await userEvent.click(
      screen.getByRole("button", { name: "Mark In Progress" }),
    );
    expect(api.setStatus).toHaveBeenCalledWith("in_progress");
  });

  it("a designer ships with an optional tracking number", async () => {
    viewer = "amara.designs";
    const api = show(orderApi(orderAt("in_progress")));
    await userEvent.click(screen.getByRole("button", { name: "Mark Shipped" }));
    const dialog = screen.getByRole("dialog", { name: "Mark Shipped" });
    await userEvent.type(
      within(dialog).getByLabelText("Tracking number (optional)"),
      "GIG-1",
    );
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Mark Shipped" }),
    );
    expect(api.setStatus).toHaveBeenCalledWith("shipped", "GIG-1");
  });

  it("a label the carrier would not sell says so in plain words", async () => {
    viewer = "amara.designs";
    const api = orderApi(orderAt("in_progress"), {
      setStatus: vi
        .fn()
        .mockRejectedValue(new ApiError("label_unavailable", "no", 503)),
    });
    show(api);
    await userEvent.click(screen.getByRole("button", { name: "Mark Shipped" }));
    const dialog = screen.getByRole("dialog", { name: "Mark Shipped" });
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Mark Shipped" }),
    );
    expect(showToast).toHaveBeenCalledWith({
      kind: "error",
      message:
        "We can't book delivery right now. We've been told and will sort it out; please try again later.",
    });
  });

  it("no access explains who can see an order and leads back", async () => {
    show(orderApi(null, { error: "nope", noAccess: true }));
    expect(screen.getByText("You can’t view this order")).toBeInTheDocument();
    expect(
      screen.getByText("Only the buyer and the designer can see an order."),
    ).toBeInTheDocument();
    await userEvent.click(
      screen.getByRole("button", { name: "Back to Orders" }),
    );
    expect(push).toHaveBeenCalledWith("/dashboard/orders");
  });

  it("a missing order says it is not available and leads back", async () => {
    show(orderApi(null, { error: "nope", notFound: true }));
    expect(screen.getByTestId("order-pane-not-found")).toBeInTheDocument();
    expect(screen.getByText("This order isn’t available")).toBeInTheDocument();
    expect(
      screen.getByText(
        "It may have been removed, or you may not have access to it.",
      ),
    ).toBeInTheDocument();
    expect(screen.queryByText("You can’t view this order")).toBeNull();
    await userEvent.click(
      screen.getByRole("button", { name: "Back to Orders" }),
    );
    expect(push).toHaveBeenCalledWith("/dashboard/orders");
  });

  it("past due_at+14 the shopper sees the refund banner and Request Refund, and sends it as an overdue dispute after asking", async () => {
    const api = show(orderApi(orderAt("in_progress", { refund_open: true })));
    expect(screen.getByTestId("order-banner")).toHaveTextContent(
      "Refund available",
    );
    await userEvent.click(
      screen.getByRole("button", { name: "Request Refund" }),
    );
    const dialog = screen.getByRole("dialog");
    expect(dialog).toHaveTextContent(/payment stays held/);
    expect(api.dispute).not.toHaveBeenCalled();
    await userEvent.click(
      within(dialog).getByRole("button", { name: "Request Refund" }),
    );
    expect(api.dispute).toHaveBeenCalledWith("overdue");
  });

  it.each(["paid", "in_progress"] as const)(
    "a %s order that is not yet 14 days late offers no refund",
    (status) => {
      show(orderApi(orderAt(status)));
      expect(
        screen.queryByRole("button", { name: "Request Refund" }),
      ).not.toBeInTheDocument();
      expect(screen.getByTestId("order-banner")).not.toHaveTextContent(
        "Refund available",
      );
    },
  );

  it("the designer is told the refund is open and is offered no refund button", () => {
    viewer = "amara.designs";
    show(orderApi(orderAt("paid", { refund_open: true })));
    expect(screen.getByTestId("order-banner")).toHaveTextContent("Refund open");
    expect(
      screen.queryByRole("button", { name: "Request Refund" }),
    ).not.toBeInTheDocument();
  });
  it("shows the due date with the days left, to the designer and the shopper", () => {
    const due = new Date();
    due.setDate(due.getDate() + 15);
    const dueAt = `${due.getFullYear()}-${String(due.getMonth() + 1).padStart(2, "0")}-${String(due.getDate()).padStart(2, "0")}T00:00:00Z`;
    show(orderApi(orderAt("paid", { due_at: dueAt })));
    expect(screen.getByTestId("order-due")).toHaveTextContent(
      /^Due \d+ \w+15 days left$/,
    );
  });

  it("an order with no due date shows no due row", () => {
    show(orderApi(orderAt("paid", { due_at: null })));
    expect(screen.queryByTestId("order-due")).not.toBeInTheDocument();
  });

  it("shows the tracking number the designer typed when shipping", () => {
    show(orderApi(orderAt("shipped", { tracking: "E2E-TEST-0001" })));
    expect(screen.getByTestId("order-tracking")).toHaveTextContent(
      "E2E-TEST-0001",
    );
  });

  it("links to the order details with a visible row", () => {
    show(orderApi(orderAt("requested")));
    expect(screen.getByRole("link", { name: "Order Details" })).toHaveAttribute(
      "href",
      "/dashboard/orders/req-1/details",
    );
  });
});
