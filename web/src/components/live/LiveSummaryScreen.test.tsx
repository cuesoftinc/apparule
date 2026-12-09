import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";
import { ToastProvider } from "@/components/dashboard/toast-context";
import { stream, summary } from "./fixtures";

const getSummary = vi.fn();
const get = vi.fn();
const publish = vi.fn();
vi.mock("@/models/repositories/live-scale-repo", () => ({
  liveScaleRepo: { highlights: () => Promise.resolve([]) },
}));
vi.mock("@/models/repositories/live-repo", () => ({
  liveRepo: {
    summary: (...a: unknown[]) => getSummary(...a),
    stream: (...a: unknown[]) => get(...a),
    publishReplay: (...a: unknown[]) => publish(...a),
  },
}));

import { LiveSummaryScreen } from "./LiveSummaryScreen";

const renderScreen = () =>
  render(
    <ToastProvider>
      <LiveSummaryScreen id="live-1" />
    </ToastProvider>,
  );

beforeEach(() => {
  getSummary.mockReset().mockResolvedValue(summary());
  get.mockReset().mockResolvedValue(stream({ status: "ended" }));
  publish
    .mockReset()
    .mockResolvedValue({ id: "p", playback_state: "processing" });
});

describe("LiveSummaryScreen", () => {
  it("shows who went live, the six numbers and the replay being made", async () => {
    renderScreen();
    const stats = await screen.findByTestId("summary-stats");
    const read = (label: string) =>
      within(stats).getByText(label).nextElementSibling?.textContent;
    expect(read("Viewers")).toBe("2.4k");
    expect(read("Peak Watching")).toBe("1.4k");
    expect(read("Time Live")).toBe("42:18");
    expect(read("Comments")).toBe("318");
    expect(read("Hearts")).toBe("4.1k");
    expect(read("New Followers")).toBe("86");
    expect(screen.getByText("Atelier Zainab")).toBeVisible();
    expect(
      screen.getByText("Ankara Fittings Live · 2.4k viewers"),
    ).toBeVisible();
    expect(screen.getByText("Processing the video")).toBeVisible();
    expect(
      screen.getByRole("progressbar", { name: "Processing the video" }),
    ).toBeVisible();
    expect(screen.getByRole("link", { name: "Discard" })).toHaveAttribute(
      "href",
      "/dashboard",
    );
  });

  it("Post as Reel publishes the replay and says so", async () => {
    const user = userEvent.setup();
    getSummary
      .mockResolvedValueOnce(summary({ replay: { state: "ready" } }))
      .mockResolvedValue(summary({ replay: { state: "processing" } }));
    renderScreen();
    await screen.findByText("Ready to post");
    await user.click(screen.getByRole("button", { name: "Post as Reel" }));
    expect(publish).toHaveBeenCalledWith("live-1");
    expect(await screen.findByText("Posting your replay")).toBeVisible();
  });

  it("a posted replay says where it is and drops the button", async () => {
    getSummary.mockResolvedValue(
      summary({ replay: { state: "published", post_id: "p" } }),
    );
    renderScreen();
    expect(await screen.findByText("Posted to your Reels")).toBeVisible();
    expect(screen.queryByRole("button", { name: "Post as Reel" })).toBeNull();
  });

  it("a replay that can't be posted says so and offers Try Again", async () => {
    const user = userEvent.setup();
    getSummary.mockResolvedValue(summary({ replay: { state: "ready" } }));
    publish.mockRejectedValue(new ApiError("recording_unavailable", "x", 409));
    renderScreen();
    await screen.findByText("Ready to post");
    await user.click(screen.getByRole("button", { name: "Post as Reel" }));
    expect(await screen.findByText("Couldn't post the replay")).toBeVisible();
    expect(screen.getByRole("button", { name: "Try Again" })).toBeVisible();
  });

  it("a live that was cut says why in plain words and offers no replay", async () => {
    getSummary.mockResolvedValue(
      summary({ status: "cut", replay: { state: "none" } }),
    );
    renderScreen();
    expect(
      await screen.findByText(
        "Your live was stopped because it broke our rules.",
      ),
    ).toBeVisible();
    expect(screen.queryByRole("button", { name: "Post as Reel" })).toBeNull();
    expect(screen.getByText("No recording for this live")).toBeVisible();
  });

  it("loads as a skeleton with both buttons off", () => {
    getSummary.mockReturnValue(new Promise(() => undefined));
    renderScreen();
    expect(screen.getByTestId("summary-skeleton")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Post as Reel" })).toBeDisabled();
    expect(screen.getByRole("button", { name: "Discard" })).toBeDisabled();
  });

  it("a failed read offers Try Again", async () => {
    const user = userEvent.setup();
    getSummary.mockRejectedValueOnce(new ApiError("internal", "x", 500));
    renderScreen();
    expect(await screen.findByText("Couldn't load your summary")).toBeVisible();
    await user.click(screen.getByRole("button", { name: "Try Again" }));
    expect(await screen.findByTestId("summary-stats")).toBeVisible();
  });

  it("rereads while the replay is processing until it is ready", async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    getSummary
      .mockResolvedValueOnce(summary())
      .mockResolvedValue(summary({ replay: { state: "ready" } }));
    renderScreen();
    await screen.findByText("Processing the video");
    await vi.advanceTimersByTimeAsync(3100);
    await waitFor(() =>
      expect(screen.getByText("Ready to post")).toBeVisible(),
    );
    vi.useRealTimers();
  });
});
