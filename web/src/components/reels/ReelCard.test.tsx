import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { fixtureReel } from "./fixtures";
import { ReelCard } from "./ReelCard";

describe("ReelCard", () => {
  it("renders the designer, price in its symbol, and the action row", () => {
    render(<ReelCard reel={fixtureReel} />);
    expect(screen.getByText("Atelier Zainab")).toBeInTheDocument();
    expect(screen.getByText("£85")).toBeInTheDocument();
    expect(screen.getByText("3.8k")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Repost" })).toBeInTheDocument();
  });

  it("Sound Toggle flips between off and on", async () => {
    render(<ReelCard reel={fixtureReel} />);
    await userEvent.click(screen.getByRole("button", { name: "Sound off" }));
    expect(
      screen.getByRole("button", { name: "Sound on" }),
    ).toBeInTheDocument();
  });

  it("the Sponsored variant carries the chip and no Repost", () => {
    render(
      <ReelCard
        reel={{
          ...fixtureReel,
          sponsored: {
            serve_id: "s",
            label: "Sponsored",
            advertiser: {
              id: "x",
              username: "x",
              display_name: "X",
              avatar_url: null,
            },
            expires_at: "2026-12-07T00:00:00Z",
          },
        }}
      />,
    );
    expect(screen.getByText("Sponsored")).toBeInTheDocument();
    expect(screen.getByText("Sponsored · Made to Measure")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /repost/i })).toBeNull();
  });

  it("loading mirrors the loaded layout and is busy", () => {
    render(<ReelCard state="loading" />);
    expect(screen.getByLabelText("Loading Reel")).toHaveAttribute(
      "aria-busy",
      "true",
    );
  });

  it("error reads Couldn’t load this Reel and retries", async () => {
    const onRetry = vi.fn();
    render(<ReelCard state="error" reel={fixtureReel} onRetry={onRetry} />);
    expect(screen.getByText("Couldn’t load this Reel")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(onRetry).toHaveBeenCalledOnce();
  });

  it("action buttons fire", async () => {
    const onLike = vi.fn();
    const onSave = vi.fn();
    render(<ReelCard reel={fixtureReel} onLike={onLike} onSave={onSave} />);
    await userEvent.click(screen.getByRole("button", { name: "Like" }));
    await userEvent.click(screen.getByRole("button", { name: "Save" }));
    expect(onLike).toHaveBeenCalledOnce();
    expect(onSave).toHaveBeenCalledOnce();
  });
});
