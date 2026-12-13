// The Orders and Samples desk and the order and sample screens (R122).
import {
  fireEvent,
  render,
  screen,
  waitFor,
  within,
} from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";
import type { AccountRef } from "@/models/entities/reel";
import type { SampleRequest, WholesaleOrder } from "@/models/entities/trade";
import { WholesaleDeskScreen } from "./WholesaleDeskScreen";
import { WholesaleOrderScreen } from "./WholesaleOrderScreen";
import { WholesaleSampleScreen } from "./WholesaleSampleScreen";

vi.mock("next/navigation", () => ({
  useRouter: () => ({ push: vi.fn(), back: vi.fn() }),
}));
const hooks = vi.hoisted(() => ({
  useWholesaleOrders: vi.fn(),
  useSampleRequests: vi.fn(),
  useWholesaleOrder: vi.fn(),
  useSampleRequest: vi.fn(),
}));
vi.mock("@/controllers/use-wholesale-orders", async (original) => ({
  ...(await original<typeof import("@/controllers/use-wholesale-orders")>()),
  ...hooks,
}));

const person = (username: string): AccountRef => ({
  id: username,
  username,
  display_name: `Name ${username}`,
  avatar_url: null,
});
const order = (over: Partial<WholesaleOrder> = {}): WholesaleOrder => ({
  id: "o1",
  state: "requested",
  as: "designer",
  buyer: person("tunde"),
  store_name: "Lagos Concept",
  designer: person("amara"),
  inquiry_id: null,
  currency: "USD",
  note: "For spring",
  decision_note: "",
  lead_time_days: null,
  total_units: 10,
  total_minor: 480_000,
  lines: [
    {
      id: "ln1",
      post_id: "l1",
      caption: "Wrap Dress",
      image_url: null,
      size_label: "M",
      quantity: 10,
      unit_price_minor: 48_000,
      accepted_unit_price_minor: null,
    },
  ],
  created_at: "2026-12-10T10:00:00Z",
  decided_at: null,
  fulfilled_at: null,
  cancelled_at: null,
  ...over,
});
const sample = (over: Partial<SampleRequest> = {}): SampleRequest => ({
  id: "s1",
  state: "requested",
  as: "designer",
  buyer: person("tunde"),
  store_name: "Lagos Concept",
  designer: person("amara"),
  post_id: "l1",
  caption: "Wrap Dress",
  image_url: null,
  size_label: "M",
  note: "For a shoot",
  decision_note: "",
  created_at: "2026-12-10T10:00:00Z",
  decided_at: null,
  shipped_at: null,
  ...over,
});
const list = <T,>(items: T[], status = "ready") => ({
  items,
  status,
  hasMore: false,
  loadingMore: false,
  more: vi.fn(),
  reload: vi.fn(),
});
const deskOf = (data: unknown, extra: Record<string, unknown> = {}) => ({
  state: { status: "ready", data },
  reload: vi.fn(),
  busy: false,
  error: null,
  clear: vi.fn(),
  accept: vi.fn().mockResolvedValue(true),
  decline: vi.fn().mockResolvedValue(true),
  cancel: vi.fn().mockResolvedValue(true),
  fulfill: vi.fn().mockResolvedValue(true),
  approve: vi.fn().mockResolvedValue(true),
  ship: vi.fn().mockResolvedValue(true),
  ...extra,
});

beforeEach(() => vi.clearAllMocks());

describe("WholesaleDeskScreen", () => {
  it("lists orders by the other side's name with the state, and samples under their tab", () => {
    hooks.useWholesaleOrders.mockReturnValue(
      list([order(), order({ id: "o2", as: "buyer", state: "accepted" })]),
    );
    hooks.useSampleRequests.mockReturnValue(list([sample()]));
    render(<WholesaleDeskScreen />);
    const rows = screen.getAllByTestId("wholesale-order-row");
    expect(rows[0]).toHaveTextContent("Lagos Concept");
    expect(rows[0]).toHaveAttribute("href", "/dashboard/wholesale/orders/o1");
    expect(rows[1]).toHaveTextContent("Name amara");
    expect(within(rows[1]).getByTestId("wholesale-state")).toHaveTextContent(
      "Accepted",
    );
    fireEvent.click(screen.getByRole("button", { name: "Samples" }));
    expect(screen.getByTestId("wholesale-sample-row")).toHaveAttribute(
      "href",
      "/dashboard/wholesale/samples/s1",
    );
  });

  it("says when there is nothing", () => {
    hooks.useWholesaleOrders.mockReturnValue(list([]));
    hooks.useSampleRequests.mockReturnValue(list([]));
    render(<WholesaleDeskScreen />);
    expect(screen.getByText("No orders yet")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Samples" }));
    expect(screen.getByText("No sample requests yet")).toBeInTheDocument();
  });
});

describe("WholesaleOrderScreen", () => {
  it("lets the buyer cancel before acceptance, and shows no payment", () => {
    const desk = deskOf(order({ as: "buyer" }));
    hooks.useWholesaleOrder.mockReturnValue(desk);
    render(<WholesaleOrderScreen id="o1" />);
    expect(screen.getByTestId("order-total")).toHaveTextContent("10 pieces");
    expect(screen.queryByRole("button", { name: "Accept Order" })).toBeNull();
    expect(document.body.textContent).not.toMatch(/pay/i);
    fireEvent.click(screen.getByRole("button", { name: "Cancel Order" }));
    expect(desk.cancel).toHaveBeenCalled();
  });

  it("lets the designer accept with a changed unit price and a lead time", async () => {
    const desk = deskOf(order());
    hooks.useWholesaleOrder.mockReturnValue(desk);
    render(<WholesaleOrderScreen id="o1" />);
    fireEvent.click(screen.getByRole("button", { name: "Accept Order" }));
    const dialog = await screen.findByRole("dialog");
    const price = within(dialog).getByLabelText("Unit price for Wrap Dress M");
    expect(price).toHaveValue("480");
    fireEvent.change(price, { target: { value: "450" } });
    fireEvent.change(within(dialog).getByLabelText("Lead Time (Days)"), {
      target: { value: "21" },
    });
    fireEvent.change(within(dialog).getByLabelText("Note to the buyer"), {
      target: { value: "Ready soon" },
    });
    fireEvent.click(
      within(dialog).getByRole("button", { name: "Accept Order" }),
    );
    await waitFor(() =>
      expect(desk.accept).toHaveBeenCalledWith({
        note: "Ready soon",
        lead_time_days: 21,
        lines: [{ line_id: "ln1", unit_price_minor: 45_000 }],
      }),
    );
  });

  it("makes the designer say why before declining", async () => {
    const desk = deskOf(order());
    hooks.useWholesaleOrder.mockReturnValue(desk);
    render(<WholesaleOrderScreen id="o1" />);
    fireEvent.click(screen.getByRole("button", { name: "Decline Order" }));
    const dialog = await screen.findByRole("dialog");
    const confirm = within(dialog).getByRole("button", {
      name: "Decline Order",
    });
    expect(confirm).toBeDisabled();
    fireEvent.change(within(dialog).getByLabelText("Reason"), {
      target: { value: "Out of stock" },
    });
    fireEvent.click(confirm);
    await waitFor(() =>
      expect(desk.decline).toHaveBeenCalledWith("Out of stock"),
    );
  });

  it("offers Mark Fulfilled on an accepted order and shows the accepted price", () => {
    const desk = deskOf(
      order({
        state: "accepted",
        lead_time_days: 28,
        decision_note: "Ready in four weeks",
        total_minor: 450_000,
        lines: [
          {
            id: "ln1",
            post_id: "l1",
            caption: "Wrap Dress",
            image_url: null,
            size_label: "M",
            quantity: 10,
            unit_price_minor: 48_000,
            accepted_unit_price_minor: 45_000,
          },
        ],
      }),
    );
    hooks.useWholesaleOrder.mockReturnValue(desk);
    render(<WholesaleOrderScreen id="o1" />);
    expect(screen.getByTestId("order-line")).toHaveTextContent("10 × $450");
    expect(screen.getByTestId("order-decision-note")).toHaveTextContent(
      "Ready in four weeks",
    );
    fireEvent.click(screen.getByRole("button", { name: "Mark Fulfilled" }));
    expect(desk.fulfill).toHaveBeenCalled();
    expect(screen.queryByRole("button", { name: "Accept Order" })).toBeNull();
  });
});

describe("WholesaleSampleScreen", () => {
  it("lets the designer approve, then mark it shipped with a note", async () => {
    const desk = deskOf(sample());
    hooks.useSampleRequest.mockReturnValue(desk);
    const { rerender } = render(<WholesaleSampleScreen id="s1" />);
    fireEvent.click(screen.getByRole("button", { name: "Approve" }));
    fireEvent.click(
      within(await screen.findByRole("dialog")).getByRole("button", {
        name: "Approve Sample",
      }),
    );
    await waitFor(() => expect(desk.approve).toHaveBeenCalledWith(""));
    const shipping = deskOf(sample({ state: "approved" }));
    hooks.useSampleRequest.mockReturnValue(shipping);
    rerender(<WholesaleSampleScreen id="s1" />);
    fireEvent.click(screen.getByRole("button", { name: "Mark Shipped" }));
    const dialog = await screen.findByRole("dialog");
    fireEvent.change(
      within(dialog).getByLabelText("Shipping note or tracking"),
      { target: { value: "Tracking 123" } },
    );
    fireEvent.click(
      within(dialog).getByRole("button", { name: "Mark Shipped" }),
    );
    await waitFor(() =>
      expect(shipping.ship).toHaveBeenCalledWith("Tracking 123"),
    );
  });

  it("needs a reason to decline, and gives the buyer no buttons", async () => {
    const desk = deskOf(sample());
    hooks.useSampleRequest.mockReturnValue(desk);
    const { unmount } = render(<WholesaleSampleScreen id="s1" />);
    fireEvent.click(screen.getByRole("button", { name: "Decline" }));
    const dialog = await screen.findByRole("dialog");
    expect(
      within(dialog).getByRole("button", { name: "Decline Sample" }),
    ).toBeDisabled();
    unmount();
    hooks.useSampleRequest.mockReturnValue(
      deskOf(
        sample({
          as: "buyer",
          state: "declined",
          decision_note: "Not in stock",
        }),
      ),
    );
    render(<WholesaleSampleScreen id="s1" />);
    expect(screen.getByTestId("sample-decision-note")).toHaveTextContent(
      "Not in stock",
    );
    expect(screen.queryByRole("button", { name: "Approve" })).toBeNull();
  });
});
