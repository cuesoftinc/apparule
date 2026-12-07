import { beforeEach, describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";

const env = vi.hoisted(() => ({ testMode: true }));
vi.mock("@/config/env", () => ({ env }));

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
    system: "imperial",
    onRetake: vi.fn(),
    onEditHeight: vi.fn(),
    ...over,
  };
  render(<BodyPanel {...props} />);
  return props;
}

beforeEach(() => {
  env.testMode = true;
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

  it("follows the unit choice: centimetres everywhere", () => {
    setup({ system: "metric" });
    expect(screen.getByText("92.7 cm")).toBeInTheDocument();
    expect(screen.getByText("173 cm")).toBeInTheDocument();
  });

  it("Retake and the height figure call back", () => {
    const props = setup();
    fireEvent.click(screen.getByTestId("vault-retake"));
    fireEvent.click(screen.getByTestId("height-stat"));
    expect(props.onRetake).toHaveBeenCalled();
    expect(props.onEditHeight).toHaveBeenCalled();
  });

  it("titles the column with no back arrow (the rail opens the vault)", () => {
    setup();
    expect(
      screen.getByRole("heading", { level: 2, name: "Your 3D Body" }),
    ).toBeInTheDocument();
    // "Back" is only the view switch; no arrow is labelled Back
    expect(document.querySelector('[aria-label="Back"]')).toBeNull();
  });

  it("switching the view swaps the render and the thumbnails", () => {
    setup();
    expect(screen.getByAltText("Front view of your 3D body")).toHaveAttribute(
      "src",
      "/demo/body-render-front.jpg",
    );
    expect(screen.getByRole("button", { name: "Front" })).toHaveAttribute(
      "aria-pressed",
      "true",
    );
    fireEvent.click(screen.getByRole("button", { name: "Side" }));
    expect(screen.getByAltText("Side view of your 3D body")).toHaveAttribute(
      "src",
      "/demo/body-render-side.jpg",
    );
    expect(
      screen.getByRole("button", { name: "Front view" }),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: "Back view" }),
    ).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Back view" }));
    expect(
      screen.getByAltText("Back view of your 3D body"),
    ).toBeInTheDocument();
  });

  it("men's values read as Chest; missing figures read as a dash", () => {
    setup({
      built: { valuesCm: { chest: 100 }, heightCm: null, photoCount: 2 },
    });
    expect(screen.getByText("Chest")).toBeInTheDocument();
    expect(screen.queryByText("Bust")).toBeNull();
    expect(screen.getByTestId("height-stat")).toHaveTextContent("—");
  });

  it("outside TEST_MODE no stock render stands in for the person", () => {
    env.testMode = false;
    setup();
    expect(screen.queryByAltText("Front view of your 3D body")).toBeNull();
  });
});
