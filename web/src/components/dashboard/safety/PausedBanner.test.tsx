import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";

let pausedAt: string | null | undefined;
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({
    status: "signed_in",
    account: {
      username: "amara.designs",
      designer: { enabled: true, paused_at: pausedAt },
    },
  }),
}));

import { PausedBanner } from "./PausedBanner";

describe("PausedBanner", () => {
  beforeEach(() => {
    pausedAt = undefined;
  });

  it("tells a paused designer why new requests are on hold", () => {
    pausedAt = "2026-12-01T09:00:00Z";
    render(<PausedBanner />);
    expect(screen.getByTestId("paused-banner")).toHaveTextContent(
      "Your posts are paused",
    );
    expect(
      screen.getByText(
        "Three orders were refunded for not starting within 90 days, so new requests are on hold. Support will review your profile.",
      ),
    ).toBeInTheDocument();
  });

  it.each([null, undefined])("shows nothing when paused_at is %s", (value) => {
    pausedAt = value;
    render(<PausedBanner />);
    expect(screen.queryByTestId("paused-banner")).toBeNull();
  });
});
