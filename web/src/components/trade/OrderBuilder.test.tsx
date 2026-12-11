// A buyer builds an order on a designer's collection (R122).
import {
  fireEvent,
  render,
  screen,
  waitFor,
  within,
} from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { ApiError } from "@/lib/api";
import type { WholesaleCollection } from "@/models/entities/trade";
import { OrderBuilder } from "./OrderBuilder";

const buying = vi.hoisted(() => ({
  busy: false,
  error: null as Error | null,
  clear: vi.fn(),
  placeOrder: vi.fn(),
  requestSample: vi.fn(),
  exportLineSheet: vi.fn(),
}));
vi.mock("@/controllers/use-wholesale-orders", async (original) => ({
  ...(await original<typeof import("@/controllers/use-wholesale-orders")>()),
  useWholesaleBuying: () => buying,
}));

const collection = (
  over: Partial<WholesaleCollection> = {},
): WholesaleCollection => ({
  designer: { username: "amara", display_name: "Amara" },
  terms: {
    enabled: true,
    min_order_units: 8,
    min_order_minor: 400_000,
    currency: "USD",
    lead_time_days: 30,
    terms: "",
  },
  looks: [
    {
      post_id: "l1",
      caption: "Wrap Dress",
      image_url: null,
      price_minor: 48_000,
      currency: "USD",
      min_units: 6,
      visible: true,
    },
    {
      post_id: "l2",
      caption: "Aso Oke Set",
      image_url: null,
      price_minor: 90_000,
      currency: "USD",
      min_units: 2,
      visible: true,
    },
  ],
  prices_locked: false,
  ...over,
});

const fill = (look: string, size: string, value: string) =>
  fireEvent.change(screen.getByLabelText(`${size} pieces of ${look}`), {
    target: { value },
  });

beforeEach(() => {
  vi.clearAllMocks();
  buying.busy = false;
  buying.error = null;
  buying.placeOrder.mockResolvedValue({ id: "ord-1" });
  buying.requestSample.mockResolvedValue({ id: "smp-1" });
  buying.exportLineSheet.mockResolvedValue(true);
});

describe("OrderBuilder", () => {
  it("draws nothing while prices are locked", () => {
    const { container } = render(
      <OrderBuilder
        username="amara"
        data={collection({ prices_locked: true })}
      />,
    );
    expect(container).toBeEmptyDOMElement();
  });

  it("keeps Send Order off until every minimum is met, saying which is short", () => {
    render(<OrderBuilder username="amara" data={collection()} />);
    const send = screen.getByRole("button", { name: "Send Order" });
    expect(send).toBeDisabled();
    fill("Wrap Dress", "M", "4");
    expect(screen.getByTestId("order-summary")).toHaveTextContent("4 pieces");
    expect(
      within(screen.getByTestId("order-summary")).getAllByTestId("order-short")
        .length,
    ).toBeGreaterThan(0);
    expect(send).toBeDisabled();
    fill("Wrap Dress", "L", "4");
    expect(screen.getByTestId("order-summary")).toHaveTextContent("8 pieces");
    expect(send).toBeEnabled();
  });

  it("holds an order that meets the pieces but not the value", () => {
    render(
      <OrderBuilder
        username="amara"
        data={collection({
          terms: {
            enabled: true,
            min_order_units: 1,
            min_order_minor: 2_000_000,
            currency: "USD",
            lead_time_days: 30,
            terms: "",
          },
        })}
      />,
    );
    fill("Aso Oke Set", "M", "2");
    expect(screen.getByRole("button", { name: "Send Order" })).toBeDisabled();
    expect(screen.getByTestId("order-summary")).toHaveTextContent(
      "Minimum order value",
    );
  });

  it("sends the size run with the note, and says it was sent", async () => {
    render(<OrderBuilder username="amara" data={collection()} />);
    fill("Wrap Dress", "M", "4");
    fill("Wrap Dress", "L", "4");
    fill("Aso Oke Set", "XL", "2");
    fireEvent.change(screen.getByLabelText("Note to the designer"), {
      target: { value: " For spring " },
    });
    fireEvent.click(screen.getByRole("button", { name: "Send Order" }));
    await waitFor(() =>
      expect(buying.placeOrder).toHaveBeenCalledWith("For spring", [
        { post_id: "l1", size_label: "M", quantity: 4 },
        { post_id: "l1", size_label: "L", quantity: 4 },
        { post_id: "l2", size_label: "XL", quantity: 2 },
      ]),
    );
    expect(await screen.findByText(/Order sent/)).toBeInTheDocument();
    expect(
      screen.getByRole("link", { name: "Orders and Samples" }),
    ).toHaveAttribute("href", "/dashboard/wholesale");
    expect(screen.getByTestId("order-summary")).toHaveTextContent("0 pieces");
  });

  it("shows the server's refusal with the minimum numbers", () => {
    buying.error = new ApiError(
      "below_minimum",
      "This look is below its minimum",
      422,
      {
        reason: "below_minimum",
        post_id: "l1",
        min_units: 6,
      },
    );
    render(<OrderBuilder username="amara" data={collection()} />);
    expect(
      screen.getByText(/This look is below its minimum/),
    ).toHaveTextContent("6 pieces");
  });

  it("shows the order-level minimums a refusal carries", () => {
    buying.error = new ApiError(
      "below_minimum",
      "The order is below the minimum",
      422,
      {
        reason: "below_minimum",
        min_order_units: 12,
        min_order_minor: 900_000,
        total_units: 10,
        total_minor: 480_000,
      },
    );
    render(<OrderBuilder username="amara" data={collection()} />);
    const text = screen.getByText(/The order is below the minimum/).textContent;
    expect(text).toContain("12 pieces");
    expect(text).toContain("$9,000");
  });

  it("requests a sample of one look in one size", async () => {
    render(<OrderBuilder username="amara" data={collection()} />);
    fireEvent.click(
      screen.getAllByRole("button", { name: "Request Sample" })[1],
    );
    const dialog = await screen.findByRole("dialog");
    fireEvent.click(within(dialog).getByRole("button", { name: "L" }));
    fireEvent.change(within(dialog).getByLabelText("Note to the designer"), {
      target: { value: "For a shoot" },
    });
    fireEvent.click(
      within(dialog).getByRole("button", { name: "Request Sample" }),
    );
    await waitFor(() =>
      expect(buying.requestSample).toHaveBeenCalledWith(
        "l2",
        "L",
        "For a shoot",
      ),
    );
    expect(await screen.findByText("Sample requested.")).toBeInTheDocument();
  });

  it("says an open sample request already exists, inside the sample sheet", async () => {
    buying.error = new ApiError("sample_open", "A sample is already open", 409);
    render(<OrderBuilder username="amara" data={collection()} />);
    fireEvent.click(
      screen.getAllByRole("button", { name: "Request Sample" })[0],
    );
    const dialog = await screen.findByRole("dialog");
    expect(
      within(dialog).getByText(
        "You already have an open sample request for this look.",
      ),
    ).toBeInTheDocument();
  });

  it("exports the line sheet", () => {
    render(<OrderBuilder username="amara" data={collection()} />);
    fireEvent.click(screen.getByRole("button", { name: "Export Line Sheet" }));
    expect(buying.exportLineSheet).toHaveBeenCalledTimes(1);
  });
});
