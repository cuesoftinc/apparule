import { describe, expect, it, vi, beforeEach } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
import { ApiError } from "@/lib/api";
import { capabilitiesRepo } from "@/models/repositories/capabilities-repo";
import {
  CapabilitiesProvider,
  isCapabilityUnavailable,
  useCapability,
} from "./use-capabilities";

vi.mock("@/models/repositories/capabilities-repo", () => ({
  capabilitiesRepo: { get: vi.fn() },
}));

const ALL_ON = {
  uploads_images: true,
  uploads_video: true,
  reels: true,
  live: true,
  ads_media: true,
  realtime: true,
  press_buyers: true,
};

function Probe() {
  return (
    <p>
      reels {String(useCapability("reels"))}, images{" "}
      {String(useCapability("uploads_images"))}
    </p>
  );
}

beforeEach(() => {
  vi.mocked(capabilitiesRepo.get).mockReset();
});

describe("CapabilitiesProvider", () => {
  it("reads every part as on until the server answers", async () => {
    vi.mocked(capabilitiesRepo.get).mockReturnValue(new Promise(() => {}));
    render(
      <CapabilitiesProvider>
        <Probe />
      </CapabilitiesProvider>,
    );
    expect(screen.getByText("reels true, images true")).toBeInTheDocument();
  });

  it("switches a part off when the server says it is off", async () => {
    vi.mocked(capabilitiesRepo.get).mockResolvedValue({
      ...ALL_ON,
      reels: false,
    });
    render(
      <CapabilitiesProvider>
        <Probe />
      </CapabilitiesProvider>,
    );
    expect(
      await screen.findByText("reels false, images true"),
    ).toBeInTheDocument();
  });

  it("keeps every part on when the API cannot be read", async () => {
    vi.mocked(capabilitiesRepo.get).mockRejectedValue(new Error("offline"));
    render(
      <CapabilitiesProvider>
        <Probe />
      </CapabilitiesProvider>,
    );
    await waitFor(() => expect(capabilitiesRepo.get).toHaveBeenCalled());
    expect(screen.getByText("reels true, images true")).toBeInTheDocument();
  });

  it("asks nothing when handed an answer", () => {
    render(
      <CapabilitiesProvider initial={{ ...ALL_ON, uploads_images: false }}>
        <Probe />
      </CapabilitiesProvider>,
    );
    expect(capabilitiesRepo.get).not.toHaveBeenCalled();
    expect(screen.getByText("reels true, images false")).toBeInTheDocument();
  });

  it("reads every part as on with no provider", () => {
    render(<Probe />);
    expect(screen.getByText("reels true, images true")).toBeInTheDocument();
  });
});

describe("isCapabilityUnavailable", () => {
  const typed = new ApiError("capability_unavailable", "Reels", 503, {
    capability: "reels",
  });

  it("recognises the typed 503 and the capability it names", () => {
    expect(isCapabilityUnavailable(typed)).toBe(true);
    expect(isCapabilityUnavailable(typed, "reels")).toBe(true);
    expect(isCapabilityUnavailable(typed, "live")).toBe(false);
  });

  it("is not fooled by another 503 or another error", () => {
    expect(
      isCapabilityUnavailable(new ApiError("service_unavailable", "x", 503)),
    ).toBe(false);
    expect(isCapabilityUnavailable(new Error("x"))).toBe(false);
  });
});
