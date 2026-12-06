import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { CapabilitiesProvider } from "@/controllers/use-capabilities";
import { ALL_CAPABILITIES } from "@/models/entities/capabilities";
import { CapabilityGate, CapabilityState } from "./CapabilityState";

describe("CapabilityGate", () => {
  it("draws its children where nothing says a part is off", () => {
    render(
      <CapabilityGate capability="reels">
        <p>the player</p>
      </CapabilityGate>,
    );
    expect(screen.getByText("the player")).toBeInTheDocument();
    expect(screen.queryByRole("status")).toBeNull();
  });

  it("draws its children when every capability is on", () => {
    render(
      <CapabilitiesProvider initial={ALL_CAPABILITIES}>
        <CapabilityGate capability="live">
          <p>the room</p>
        </CapabilityGate>
      </CapabilitiesProvider>,
    );
    expect(screen.getByText("the room")).toBeInTheDocument();
  });

  it("draws the quiet state, not the children, where the part is off", () => {
    render(
      <CapabilitiesProvider initial={{ ...ALL_CAPABILITIES, reels: false }}>
        <CapabilityGate capability="reels">
          <p>the player</p>
        </CapabilityGate>
      </CapabilitiesProvider>,
    );
    expect(screen.queryByText("the player")).toBeNull();
    expect(
      screen.getByRole("heading", {
        name: "Reels aren’t available on this site yet",
      }),
    ).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Back to Home" })).toHaveAttribute(
      "href",
      "/dashboard",
    );
  });

  it("gates each part on its own switch", () => {
    render(
      <CapabilitiesProvider initial={{ ...ALL_CAPABILITIES, live: false }}>
        <CapabilityGate capability="reels">
          <p>the player</p>
        </CapabilityGate>
        <CapabilityGate capability="live">
          <p>the room</p>
        </CapabilityGate>
      </CapabilitiesProvider>,
    );
    expect(screen.getByText("the player")).toBeInTheDocument();
    expect(screen.queryByText("the room")).toBeNull();
    expect(
      screen.getByText("Live isn’t available on this site yet"),
    ).toBeInTheDocument();
  });
});

describe("CapabilityState", () => {
  it.each([
    ["uploads_images", "Photo uploads aren’t available on this site yet"],
    ["uploads_video", "Video uploads aren’t available on this site yet"],
    ["reels", "Reels aren’t available on this site yet"],
    ["live", "Live isn’t available on this site yet"],
    ["ads_media", "Ads aren’t available on this site yet"],
  ] as const)("says %s plainly", (name, title) => {
    render(<CapabilityState name={name} />);
    expect(screen.getByRole("heading", { name: title })).toBeInTheDocument();
    expect(screen.getByRole("status")).toHaveAttribute("data-state", "empty");
  });
});
