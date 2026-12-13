import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { fixtureReel } from "./fixtures";
import { ReelSideActions } from "./ReelSideActions";
import { ReelNavigation } from "./ReelNavigation";

function setup(reel = fixtureReel) {
  const h = {
    onLike: vi.fn(),
    onComment: vi.fn(),
    onRepost: vi.fn(),
    onShare: vi.fn(),
    onSave: vi.fn(),
  };
  render(<ReelSideActions reel={reel} {...h} />);
  return h;
}

describe("ReelSideActions", () => {
  it("shows compact counts under like, comment, repost and share", () => {
    setup();
    expect(screen.getByText("3.8k")).toBeInTheDocument();
    expect(screen.getByText("214")).toBeInTheDocument();
    expect(screen.getByText("96")).toBeInTheDocument();
    expect(screen.getByText("471")).toBeInTheDocument();
  });

  it("shows the save count under Save", () => {
    setup();
    expect(screen.getByText("52")).toBeInTheDocument();
  });

  it("each control fires its handler", async () => {
    const h = setup();
    await userEvent.click(screen.getByRole("button", { name: "Like" }));
    await userEvent.click(screen.getByRole("button", { name: "Comment" }));
    await userEvent.click(screen.getByRole("button", { name: "Repost" }));
    await userEvent.click(screen.getByRole("button", { name: "Share" }));
    await userEvent.click(screen.getByRole("button", { name: "Save" }));
    for (const fn of Object.values(h)) expect(fn).toHaveBeenCalledOnce();
  });

  it("names and presses the on states", () => {
    setup({ ...fixtureReel, liked: true, saved: true, reposted: true });
    expect(screen.getByRole("button", { name: "Unlike" })).toHaveAttribute(
      "aria-pressed",
      "true",
    );
    expect(
      screen.getByRole("button", { name: "Remove from saved" }),
    ).toHaveAttribute("aria-pressed", "true");
    expect(
      screen.getByRole("button", { name: "Remove repost" }),
    ).toHaveAttribute("aria-pressed", "true");
  });

  it("a sponsored Reel carries no Repost control (SI-6)", () => {
    setup({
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
    });
    expect(screen.queryByRole("button", { name: /repost/i })).toBeNull();
  });

  it("a zero count draws no number", () => {
    setup({ ...fixtureReel, repost_count: 0 });
    expect(screen.queryByText("0")).toBeNull();
  });
});

describe("ReelNavigation", () => {
  it("disables Previous at the first Reel and Next at the last", () => {
    const { rerender } = render(
      <ReelNavigation
        canPrev={false}
        canNext
        onPrev={() => {}}
        onNext={() => {}}
      />,
    );
    expect(
      screen.getByRole("button", { name: "Previous Reel" }),
    ).toBeDisabled();
    expect(screen.getByRole("button", { name: "Next Reel" })).toBeEnabled();
    rerender(
      <ReelNavigation
        canPrev
        canNext={false}
        onPrev={() => {}}
        onNext={() => {}}
      />,
    );
    expect(screen.getByRole("button", { name: "Next Reel" })).toBeDisabled();
  });

  it("fires on click", async () => {
    const onPrev = vi.fn();
    const onNext = vi.fn();
    render(<ReelNavigation canPrev canNext onPrev={onPrev} onNext={onNext} />);
    await userEvent.click(screen.getByRole("button", { name: "Next Reel" }));
    await userEvent.click(
      screen.getByRole("button", { name: "Previous Reel" }),
    );
    expect(onNext).toHaveBeenCalledOnce();
    expect(onPrev).toHaveBeenCalledOnce();
  });
});
