import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { PostJob } from "@/controllers/use-posting-job";
import { PostingDialog } from "./PostingDialog";

const base: PostJob = {
  kind: "story",
  phase: "uploading",
  fraction: 0.42,
  message: null,
  limitHit: false,
  designerRequired: false,
  appealToken: null,
  review: "idle",
};

function setup(job: Partial<PostJob>) {
  const props = {
    onDone: vi.fn(),
    onDismiss: vi.fn(),
    onCancel: vi.fn(),
    onTryAgain: vi.fn(),
    onReview: vi.fn(),
    onReplace: vi.fn(),
    onHome: vi.fn(),
  };
  render(
    <PostingDialog
      job={{ ...base, ...job }}
      preview={null}
      thumb={null}
      mediaKind="photo"
      {...props}
    />,
  );
  return props;
}

describe("PostingDialog", () => {
  it("uploading shows the percentage and a cancel control", async () => {
    const props = setup({});
    expect(screen.getByText("Uploading · 42%")).toBeInTheDocument();
    expect(screen.getByRole("progressbar")).toHaveAttribute(
      "aria-valuenow",
      "42",
    );
    await userEvent.click(screen.getByRole("button", { name: /cancel/i }));
    expect(props.onCancel).toHaveBeenCalled();
  });

  it("checking says the gate is looking", () => {
    setup({ phase: "checking" });
    expect(
      screen.getByText("Checking it follows our rules"),
    ).toBeInTheDocument();
  });

  it("a starting safety check says so and how long it can take", () => {
    setup({ phase: "starting" });
    expect(
      screen.getByText("Starting the safety check, up to two minutes"),
    ).toBeInTheDocument();
    expect(screen.queryByText(/Uploading/)).toBeNull();
  });

  it("Done leaves the screen", async () => {
    const props = setup({});
    await userEvent.click(screen.getByRole("button", { name: "Done" }));
    expect(props.onDone).toHaveBeenCalled();
  });

  it("a failure offers Try Again", async () => {
    const props = setup({ phase: "failed", message: "No connection" });
    const retries = screen.getAllByRole("button", { name: "Try Again" });
    expect(retries.length).toBeGreaterThan(0);
    await userEvent.click(retries[0]!);
    expect(props.onTryAgain).toHaveBeenCalled();
  });

  it("a refusal is Not Accepted, with review only for an unsure photo", async () => {
    const props = setup({
      phase: "refused",
      message: "This does not look like a fashion photo.",
      appealToken: "tok",
    });
    expect(screen.getByText("This story was not accepted")).toBeVisible();
    await userEvent.click(
      screen.getByRole("button", { name: "Ask for Review" }),
    );
    expect(props.onReview).toHaveBeenCalled();
    await userEvent.click(
      screen.getByRole("button", { name: "Choose Another" }),
    );
    expect(props.onReplace).toHaveBeenCalled();
  });

  it("a story limit names the limit and goes Home", async () => {
    const props = setup({ phase: "gone", limitHit: true });
    expect(screen.getByText("Stories are not available")).toBeVisible();
    expect(screen.getByText(/limit of 30 stories/)).toBeVisible();
    await userEvent.click(screen.getByRole("button", { name: "Back to Home" }));
    expect(props.onHome).toHaveBeenCalled();
  });

  it("a Reel names Reels", () => {
    setup({ kind: "reel", phase: "gone" });
    expect(screen.getByText("Reels are not available")).toBeVisible();
  });
});
