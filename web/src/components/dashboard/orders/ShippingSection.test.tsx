import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { describe, expect, it, vi } from "vitest";
import { ApiError } from "@/lib/api";
import type { CommissionRequest, Shipment } from "@/models";
import { orderAt } from "./pane-test-utils";
import { ShippingSection } from "./ShippingSection";

const rates = [
  {
    id: "r1",
    carrier: "mock",
    service: "Express",
    amount_cents: 12_000,
    insurance_cents: 600,
    insured_cents: 40_000,
    currency: "NGN",
    eta_min_days: 1,
    eta_max_days: 4,
    duties_included: false,
    expires_at: "2099-01-01T00:00:00Z",
  },
  {
    id: "r2",
    carrier: "mock",
    service: "Standard",
    amount_cents: 8_000,
    insurance_cents: 600,
    insured_cents: 40_000,
    currency: "NGN",
    eta_min_days: 3,
    eta_max_days: 7,
    duties_included: false,
    expires_at: "2099-01-01T00:00:00Z",
  },
];
const shipment = (selected: Shipment["selected"] = null): Shipment => ({
  ship_from: {},
  ship_to: {} as Shipment["ship_to"],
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
  rates,
  selected,
  duties_payer: "buyer_at_delivery",
  duties_note:
    "Import duties and taxes are set by US customs and are not in this price.",
  carrier: null,
  tracking_number: null,
  status: selected ? "selected" : "quoted",
  events: [],
});
const quoted = (shipping: Shipment | null): CommissionRequest => ({
  ...orderAt("quoted"),
  quote_cents: 70_000,
  currency: "NGN",
  shipping,
});

function detailOf(over: object = {}) {
  return {
    shippingQuotes: vi.fn().mockResolvedValue(quoted(shipment())),
    selectShipping: vi.fn().mockResolvedValue(quoted(shipment(rates[1]!))),
    updateDelivery: vi.fn().mockResolvedValue(quoted(null)),
    ...over,
  };
}

describe("ShippingSection", () => {
  it("shows a skeleton while the carrier is asked, then the rates and the duties note", async () => {
    const detail = detailOf();
    const order = quoted(null);
    const { rerender } = render(
      <ShippingSection order={order} detail={detail} onOff={vi.fn()} />,
    );
    expect(screen.getByTestId("shipping-skeleton")).toBeInTheDocument();
    expect(detail.shippingQuotes).toHaveBeenCalledTimes(1);
    rerender(
      <ShippingSection
        order={quoted(shipment())}
        detail={detail}
        onOff={vi.fn()}
      />,
    );
    await waitFor(() =>
      expect(screen.queryByTestId("shipping-skeleton")).not.toBeInTheDocument(),
    );
    expect(screen.getAllByRole("radio")).toHaveLength(2);
    expect(screen.getByTestId("duties-note")).toHaveTextContent(
      "not in this price",
    );
    expect(
      screen.getByText("Choose a shipping option to pay."),
    ).toBeInTheDocument();
  });

  it("shows the days a carrier gave, one number for a single day count, and none when it gave none", async () => {
    const eta = (min: number, max: number, id: string, service: string) => ({
      ...rates[0]!,
      id,
      service,
      eta_min_days: min,
      eta_max_days: max,
    });
    const sh = {
      ...shipment(),
      rates: [
        eta(2, 4, "a", "Range"),
        eta(3, 3, "b", "Single"),
        eta(0, 0, "c", "Unknown"),
      ],
    };
    render(
      <ShippingSection
        order={quoted(sh)}
        detail={detailOf()}
        onOff={vi.fn()}
      />,
    );
    expect(screen.getByTestId("shipping-rate-range")).toHaveTextContent(
      "2–4 days · mock",
    );
    expect(screen.getByTestId("shipping-rate-single")).toHaveTextContent(
      "3 days · mock",
    );
    const unknown = screen.getByTestId("shipping-rate-unknown");
    expect(unknown).toHaveTextContent("mock");
    expect(unknown).not.toHaveTextContent("0–0");
    expect(unknown).not.toHaveTextContent("days");
  });

  it("totals the design and the chosen shipping", async () => {
    const detail = detailOf();
    render(
      <ShippingSection
        order={quoted(shipment(rates[1]!))}
        detail={detail}
        onOff={vi.fn()}
      />,
    );
    const total = await screen.findByTestId("shipping-total");
    expect(total).toHaveTextContent("Total");
    expect(screen.getByTestId("shipping-insured")).toHaveTextContent(
      "Insured at",
    );
    expect(screen.getByRole("radio", { name: /Standard/ })).toHaveAttribute(
      "aria-checked",
      "true",
    );
    await userEvent.click(screen.getByRole("radio", { name: /Express/ }));
    expect(detail.selectShipping).toHaveBeenCalledWith("r1");
  });

  it("steps aside when the deployment has no carrier", async () => {
    const onOff = vi.fn();
    const detail = detailOf({
      shippingQuotes: vi
        .fn()
        .mockRejectedValue(new ApiError("shipping_unavailable", "off", 404)),
    });
    render(
      <ShippingSection order={quoted(null)} detail={detail} onOff={onOff} />,
    );
    await waitFor(() => expect(onOff).toHaveBeenCalled());
  });

  it("says when the designer has no pickup address", async () => {
    const detail = detailOf({
      shippingQuotes: vi
        .fn()
        .mockRejectedValue(new ApiError("ship_from_missing", "x", 409)),
    });
    render(
      <ShippingSection order={quoted(null)} detail={detail} onOff={vi.fn()} />,
    );
    expect(
      await screen.findByTestId("shipping-pickup-missing"),
    ).toBeInTheDocument();
  });

  it("offers to fix an address the API refused", async () => {
    const detail = detailOf({
      shippingQuotes: vi
        .fn()
        .mockRejectedValue(
          new ApiError(
            "address_invalid",
            "Your delivery address needs fixing",
            422,
            { fields: [{ field: "postal_code", message: "Required" }] },
          ),
        ),
    });
    render(
      <ShippingSection order={quoted(null)} detail={detail} onOff={vi.fn()} />,
    );
    expect(
      await screen.findByTestId("shipping-address-problem"),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: "Edit Address" }),
    ).toBeInTheDocument();
  });
});
