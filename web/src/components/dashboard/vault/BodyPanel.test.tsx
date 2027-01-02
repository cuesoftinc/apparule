import { beforeEach, describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";

const body3d = vi.hoisted(() => vi.fn());
vi.mock("@/components/body-viewer/Body3D", () => ({
  Body3D: (props: { view?: string }) => {
    body3d(props);
    return <div data-testid="body3d-stub" data-view={props.view} />;
  },
}));

import { BodyPanel, type BodyPanelProps } from "./BodyPanel";

const built = {
  valuesCm: {
    bust: 92.7,
    waist: 73.7,
    hip: 104.1,
    shoulder: 38.1,
    trouser_length: 101.6,
  },
  heightCm: 172.7,
  photoCount: 2,
};

function setup(over: Partial<BodyPanelProps> = {}) {
  const props: BodyPanelProps = {
    accountName: "Kiki Adeyemi",
    avatarSrc: null,
    freshness: "fresh",
    measuredLabel: "Measured 12 days ago",
    built,
    template: "women",
    system: "imperial",
    onRetake: vi.fn(),
    onEditHeight: vi.fn(),
    ...over,
  };
  render(<BodyPanel {...props} />);
  return props;
}

beforeEach(() => {
  body3d.mockClear();
});

describe("BodyPanel", () => {
  it("shows the summary card, the callouts and the three figures", () => {
    setup();
    expect(screen.getByText("Your 3D Body")).toBeInTheDocument();
    expect(screen.getByText("Measured 12 days ago")).toBeInTheDocument();
    expect(screen.getByText("Built from Your 2 Photos")).toBeInTheDocument();
    expect(screen.getByText("3D Preview")).toBeInTheDocument();
    expect(screen.getByText("36.5 in")).toBeInTheDocument();
    expect(screen.getByText("29.0 in")).toBeInTheDocument();
    expect(screen.getByText("41.0 in")).toBeInTheDocument();
    expect(screen.getByText("5 ft 8 in")).toBeInTheDocument();
    expect(screen.getByText("15.0 in")).toBeInTheDocument();
    expect(screen.getByText("40.0 in")).toBeInTheDocument();
  });

  it("marks only the figures that are less certain", () => {
    setup({
      built: { ...built, lessCertain: ["bust", "waist", "hip", "shoulder"] },
    });
    const marked = screen
      .getAllByTestId("less-certain")
      .map((dot) => dot.parentElement?.parentElement?.firstChild?.textContent);
    expect(marked.sort()).toEqual(["15.0 in", "29.0 in", "36.5 in", "41.0 in"]);
  });

  it("follows the unit choice: centimetres everywhere", () => {
    setup({ system: "metric" });
    expect(screen.getByText("92.7 cm")).toBeInTheDocument();
    expect(screen.getByText("173 cm")).toBeInTheDocument();
  });

  it("shows the person's own 3D body and the view buttons turn it", () => {
    setup();
    expect(screen.getByTestId("body3d-stub")).toHaveAttribute(
      "data-view",
      "front",
    );
    expect(screen.getByRole("button", { name: "Front" })).toHaveAttribute(
      "aria-pressed",
      "true",
    );
    fireEvent.click(screen.getByRole("button", { name: "Side" }));
    expect(screen.getByTestId("body3d-stub")).toHaveAttribute(
      "data-view",
      "side",
    );
  });

  it("men's values read as Chest; missing figures read as a dash", () => {
    setup({
      template: "men",
      built: { valuesCm: { chest: 100 }, heightCm: null, photoCount: 2 },
    });
    expect(screen.getByText("Chest")).toBeInTheDocument();
    expect(screen.queryByText("Bust")).toBeNull();
    expect(screen.getByTestId("height-stat")).toHaveTextContent("—");
  });
});
