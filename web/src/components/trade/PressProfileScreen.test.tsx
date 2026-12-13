// The public press profile (R122) draws what GET /press/{username} answers.
import { fireEvent, render, screen } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { PressProfileScreen } from "./PressProfileScreen";

vi.mock("next/navigation", () => ({
  useRouter: () => ({ push: vi.fn(), back: vi.fn() }),
}));
const hook = vi.hoisted(() => ({ usePressPublicProfile: vi.fn() }));
vi.mock("@/controllers/use-trade", () => hook);

const profile = (status: string) => ({
  person: {
    id: "acc-ada",
    username: "ada.o",
    display_name: "Ada Obi",
    avatar_url: null,
  },
  outlet: "Vogue Africa",
  outlet_url: "https://vogue.example",
  job_title: "Fashion Editor",
  country: "NG",
  bio: "Covers the Lagos shows.",
  verification: {
    status,
    badge: status === "verified",
    requested_at: null,
    decided_at: null,
  },
});

beforeEach(() => vi.clearAllMocks());

describe("PressProfileScreen", () => {
  it("shows the outlet with the Verified Press badge once staff verified it", () => {
    hook.usePressPublicProfile.mockReturnValue({
      state: { status: "ready", data: profile("verified") },
      reload: vi.fn(),
    });
    render(<PressProfileScreen username="ada.o" />);
    expect(screen.getByText("Vogue Africa")).toBeInTheDocument();
    expect(screen.getByText("Role: Fashion Editor")).toBeInTheDocument();
    expect(screen.getByText("Covers the Lagos shows.")).toBeInTheDocument();
    expect(screen.getByTestId("press-outlet-link")).toHaveAttribute(
      "href",
      "https://vogue.example",
    );
    expect(screen.getByTestId("press-badge")).toBeInTheDocument();
    expect(
      screen.queryByText("Staff have not verified this press account yet."),
    ).toBeNull();
  });

  it("says staff have not verified it, with no badge, for a pending account", () => {
    hook.usePressPublicProfile.mockReturnValue({
      state: { status: "ready", data: profile("pending") },
      reload: vi.fn(),
    });
    render(<PressProfileScreen username="ada.o" />);
    expect(screen.queryByTestId("press-badge")).toBeNull();
    expect(
      screen.getByText("Staff have not verified this press account yet."),
    ).toBeInTheDocument();
  });

  it("says the profile is not available for an account that is not press", () => {
    hook.usePressPublicProfile.mockReturnValue({
      state: { status: "denied", reason: "not_found" },
      reload: vi.fn(),
    });
    render(<PressProfileScreen username="nobody" />);
    expect(
      screen.getByText("This press profile isn’t available."),
    ).toBeInTheDocument();
  });

  it("offers a retry when the page failed to load", () => {
    const reload = vi.fn();
    hook.usePressPublicProfile.mockReturnValue({
      state: { status: "error", offline: false },
      reload,
    });
    render(<PressProfileScreen username="ada.o" />);
    fireEvent.click(screen.getByRole("button", { name: /try again/i }));
    expect(reload).toHaveBeenCalled();
  });
});
