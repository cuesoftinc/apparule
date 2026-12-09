import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ReelDetailsDialog } from "./ReelDetailsDialog";

function setup(over: Partial<Parameters<typeof ReelDetailsDialog>[0]> = {}) {
  const props = {
    loading: false,
    designer: true,
    clipMs: 20_000,
    trim: { startMs: 0, endMs: 20_000 },
    frames: ["a", "b", "c", "d"],
    cover: 0,
    uploadedCover: null,
    caption: "",
    look: null,
    checkFailed: false,
    onTrim: vi.fn(),
    onCover: vi.fn(),
    onUploadCover: vi.fn(),
    onCaption: vi.fn(),
    onTagLook: vi.fn(),
    onPost: vi.fn(),
    onBecomeDesigner: vi.fn(),
    onClose: vi.fn(),
    ...over,
  };
  render(<ReelDetailsDialog {...props} />);
  return props;
}

describe("ReelDetailsDialog", () => {
  it("shows the trim bar, cover, caption and Post Reel", async () => {
    const props = setup();
    expect(screen.getByTestId("trim-bar")).toBeInTheDocument();
    expect(screen.getByTestId("cover-picker")).toBeInTheDocument();
    await userEvent.click(screen.getByTestId("reel-post"));
    expect(props.onPost).toHaveBeenCalled();
  });

  it("the caption holds 300 characters and counts them", () => {
    setup({ caption: "Hello" });
    expect(screen.getByLabelText("Caption")).toHaveAttribute(
      "maxlength",
      "300",
    );
    expect(screen.getByText("5 of 300 characters")).toBeInTheDocument();
  });

  it("loading shows placeholders and no form", () => {
    setup({ loading: true });
    expect(screen.queryByTestId("trim-bar")).toBeNull();
    expect(
      screen.getByTestId("reel-details").querySelector("[data-state=loading]"),
    ).not.toBeNull();
  });

  it("a failed check shows the banner and Try Again", async () => {
    const props = setup({ checkFailed: true });
    expect(screen.getByText("Couldn’t check this Reel")).toBeVisible();
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(props.onPost).toHaveBeenCalled();
  });

  it("a clip trimmed under 3 seconds cannot be posted", () => {
    setup({ trim: { startMs: 0, endMs: 2_000 } });
    expect(screen.getByText("Reels are at least 3 seconds")).toBeVisible();
    expect(screen.getByTestId("reel-post")).toBeDisabled();
  });

  it("the tagged look fills the price, read only", () => {
    setup({
      look: {
        postId: "p1",
        title: "Ankara Suit",
        priceMinor: 8_500,
        currency: "NGN",
        thumbUrl: null,
      },
    });
    expect(screen.getByText("Ankara Suit")).toBeVisible();
    expect(screen.getByLabelText("Price")).toHaveAttribute("readonly");
  });

  it("a non-designer sees the designers-only message", async () => {
    const props = setup({ designer: false });
    expect(screen.getByText("Reels are for designers")).toBeVisible();
    expect(screen.queryByTestId("reel-post")).toBeNull();
    expect(
      screen.getByRole("link", { name: "Become a Designer" }),
    ).toHaveAttribute("href", "/dashboard/designer/onboarding");
    await userEvent.click(screen.getByRole("button", { name: "Close" }));
    expect(props.onClose).toHaveBeenCalled();
  });
});
