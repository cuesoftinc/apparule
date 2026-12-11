// Measurement Sharing (R5): a client accepts or declines a designer's request,
// stops a share, and shares with a designer first; a minor is told why not.
import { beforeEach, describe, expect, it, vi } from "vitest";
import {
  fireEvent,
  render,
  screen,
  waitFor,
  within,
} from "@testing-library/react";
import { ApiError } from "@/lib/api";
import type { MeasurementShare } from "@/models/entities/client-book";
import { ToastProvider } from "../toast-context";

const useMyShares = vi.fn();
vi.mock("@/controllers/use-client-book", () => ({
  useMyShares: () => useMyShares(),
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push: vi.fn(), back: vi.fn() }),
}));

import { MeasurementSharingPane } from "./MeasurementSharingPane";

const share = (over: Partial<MeasurementShare>): MeasurementShare => ({
  id: "s1",
  status: "pending",
  requested_by: "designer",
  username: "amara.designs",
  display_name: "Amara Okoye",
  avatar_url: null,
  consented_at: null,
  revoked_at: null,
  created_at: "2026-12-01T00:00:00Z",
  ...over,
});

const data = (over: Record<string, unknown> = {}) => ({
  shares: [],
  loading: false,
  error: false,
  reload: vi.fn(),
  accept: vi.fn().mockResolvedValue(undefined),
  revoke: vi.fn().mockResolvedValue(undefined),
  shareWith: vi.fn().mockResolvedValue(undefined),
  ...over,
});

const view = () =>
  render(
    <ToastProvider>
      <MeasurementSharingPane />
    </ToastProvider>,
  );

beforeEach(() => {
  useMyShares.mockReset().mockReturnValue(data());
});

describe("Measurement Sharing", () => {
  it("shows the skeleton, then says no designer can see anything", () => {
    useMyShares.mockReturnValue(data({ loading: true }));
    const { unmount } = view();
    expect(screen.getByTestId("rows-skeleton")).toBeInTheDocument();
    unmount();
    useMyShares.mockReturnValue(data());
    view();
    expect(
      screen.getByText("No designer can see your measurements."),
    ).toBeInTheDocument();
  });

  it("accepts or declines a request from a designer", async () => {
    const d = data({ shares: [share({})] });
    useMyShares.mockReturnValue(d);
    view();
    const row = screen.getByTestId("share-request");
    expect(within(row).getByText("Amara Okoye")).toBeInTheDocument();
    fireEvent.click(within(row).getByRole("button", { name: "Share" }));
    await waitFor(() => expect(d.accept).toHaveBeenCalledWith("s1"));
    fireEvent.click(within(row).getByRole("button", { name: "Decline" }));
    await waitFor(() => expect(d.revoke).toHaveBeenCalledWith("s1"));
  });

  it("stops an active share", async () => {
    const d = data({ shares: [share({ status: "active" })] });
    useMyShares.mockReturnValue(d);
    view();
    fireEvent.click(screen.getByRole("button", { name: "Stop Sharing" }));
    await waitFor(() => expect(d.revoke).toHaveBeenCalledWith("s1"));
  });

  it("shares with a designer first, and says why a minor cannot", async () => {
    const d = data();
    useMyShares.mockReturnValue(d);
    view();
    const input = screen.getByLabelText("Designer username");
    fireEvent.change(input, { target: { value: "@amara.designs" } });
    fireEvent.click(screen.getByRole("button", { name: "Share" }));
    await waitFor(() =>
      expect(d.shareWith).toHaveBeenCalledWith("amara.designs"),
    );

    d.shareWith.mockRejectedValueOnce(
      new ApiError("minor_cannot_share", "no", 403),
    );
    fireEvent.change(input, { target: { value: "amara.designs" } });
    fireEvent.click(screen.getByRole("button", { name: "Share" }));
    expect(
      await screen.findByText(/Answer the age question/),
    ).toBeInTheDocument();
  });
});
