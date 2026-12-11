import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import type { Shipment } from "@/models";
import { ShippingDocuments } from "./ShippingDocuments";

const shipment = (over: Partial<Shipment> = {}): Shipment => ({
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
  rates: [],
  selected: null,
  duties_payer: "buyer_at_delivery",
  duties_note: "",
  carrier: "DHLExpress",
  tracking_number: "T1",
  status: "label_created",
  events: [],
  ...over,
});

describe("ShippingDocuments", () => {
  it("offers the label and, where the carrier returns one, the commercial invoice, in a new tab", () => {
    render(
      <ShippingDocuments
        shipment={shipment({
          label_url: "https://f/label.pdf",
          label_format: "PDF",
          invoice_url: "https://f/invoice.pdf",
        })}
      />,
    );
    const label = screen.getByRole("link", { name: /Download Label/ });
    expect(label).toHaveAttribute("href", "https://f/label.pdf");
    expect(label).toHaveAttribute("target", "_blank");
    expect(label).toHaveTextContent("PDF");
    expect(
      screen.getByRole("link", { name: "Commercial Invoice" }),
    ).toHaveAttribute("href", "https://f/invoice.pdf");
  });
  it("has no invoice button when the carrier gave no invoice, and nothing before a label exists", () => {
    const { rerender, container } = render(
      <ShippingDocuments
        shipment={shipment({ label_url: "https://f/label.pdf" })}
      />,
    );
    expect(
      screen.queryByRole("link", { name: "Commercial Invoice" }),
    ).not.toBeInTheDocument();
    rerender(<ShippingDocuments shipment={shipment({ label_url: null })} />);
    expect(container).toBeEmptyDOMElement();
  });
});
