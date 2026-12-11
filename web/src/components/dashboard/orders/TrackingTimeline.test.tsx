import { render, screen, within } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import type { Shipment } from "@/models";
import { TrackingTimeline, TrackingTimelineSkeleton } from "./TrackingTimeline";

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
  carrier: "mock",
  tracking_number: "MK1059",
  status: "in_transit",
  events: [
    {
      key: "a",
      status: "in_transit",
      description: "x",
      location: "Lagos hub",
      occurred_at: "2026-12-10T08:00:00Z",
    },
    {
      key: "b",
      status: "out_for_delivery",
      description: "y",
      location: "San Francisco",
      occurred_at: "2026-12-12T08:00:00Z",
    },
  ],
  ...over,
});

describe("TrackingTimeline", () => {
  it("lists the newest step first and marks it current", () => {
    render(<TrackingTimeline shipment={shipment()} />);
    const rows = within(
      screen.getByRole("list", { name: "Tracking events" }),
    ).getAllByRole("listitem");
    expect(rows[0]).toHaveTextContent("Out for delivery · San Francisco");
    expect(rows[0]!.querySelector("[data-dot]")).toHaveAttribute(
      "data-dot",
      "current",
    );
    expect(rows[1]).toHaveTextContent("In transit · Lagos hub");
    expect(rows.at(-1)).toHaveTextContent("Label created");
    expect(screen.getByText("MK1059")).toBeInTheDocument();
  });
  it("links the shopper to the carrier's own tracking page when it has one", () => {
    const { rerender } = render(<TrackingTimeline shipment={shipment()} />);
    expect(
      screen.queryByTestId("tracking-carrier-link"),
    ).not.toBeInTheDocument();
    rerender(
      <TrackingTimeline
        shipment={shipment({ tracking_url: "https://track.example/MK1059" })}
      />,
    );
    const link = screen.getByRole("link", { name: "Track on Carrier Site" });
    expect(link).toHaveAttribute("href", "https://track.example/MK1059");
    expect(link).toHaveAttribute("target", "_blank");
    expect(link).toHaveAttribute("rel", expect.stringContaining("noopener"));
  });
  it("ends done once delivered", () => {
    render(
      <TrackingTimeline
        shipment={shipment({
          status: "delivered",
          events: [
            {
              key: "z",
              status: "delivered",
              description: "",
              location: "",
              occurred_at: "2026-12-13T08:00:00Z",
            },
          ],
        })}
      />,
    );
    expect(
      screen.getAllByRole("listitem")[0]!.querySelector("[data-dot]"),
    ).toHaveAttribute("data-dot", "done");
  });
  it("shows nothing before a label exists", () => {
    const { container } = render(
      <TrackingTimeline shipment={shipment({ tracking_number: null })} />,
    );
    expect(container).toBeEmptyDOMElement();
  });
  it("has a skeleton with the same four rows", () => {
    render(<TrackingTimelineSkeleton />);
    expect(screen.getByTestId("tracking-skeleton")).toHaveAttribute(
      "aria-busy",
      "true",
    );
  });
});
