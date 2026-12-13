import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { CapturedMedia } from "@/controllers/use-creator-camera";
import { StoryEditScreen } from "./StoryEditScreen";

const media: CapturedMedia = {
  file: new File(["x"], "a.jpg", { type: "image/jpeg" }),
  previewUrl: "blob:a",
  kind: "photo",
  durationMs: 0,
  posterUrl: "blob:a",
};

function setup(over: Partial<Parameters<typeof StoryEditScreen>[0]> = {}) {
  const props = {
    media,
    text: "",
    onText: vi.fn(),
    look: null,
    onTagLook: vi.fn(),
    audience: "followers" as const,
    onAudience: vi.fn(),
    canEveryone: true,
    failed: false,
    onClose: vi.fn(),
    onRetry: vi.fn(),
    onPost: vi.fn(),
    ...over,
  };
  render(<StoryEditScreen {...props} />);
  if (!props.failed)
    fireEvent.load(screen.getByAltText("Preview of your story"));
  return props;
}

describe("StoryEditScreen", () => {
  it("shows a loading card until the picture is read", () => {
    setup();
    expect(screen.getByTestId("story-card")).toHaveAttribute("data-loaded");
    expect(screen.queryByTestId("story-edit-loading")).toBeNull();
  });

  it("the loading card shows before the picture is read", () => {
    render(
      <StoryEditScreen
        media={media}
        text=""
        onText={vi.fn()}
        look={null}
        onTagLook={null}
        audience="followers"
        onAudience={vi.fn()}
        canEveryone
        failed={false}
        onClose={vi.fn()}
        onRetry={vi.fn()}
        onPost={vi.fn()}
      />,
    );
    expect(screen.getByTestId("story-edit-loading")).toBeInTheDocument();
  });

  it("a picture that cannot be read is the error state with Try Again", async () => {
    const props = setup();
    fireEvent.error(screen.getByAltText("Preview of your story"));
    expect(screen.getByText("Couldn’t open this photo")).toBeVisible();
    await userEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(props.onRetry).toHaveBeenCalled();
  });

  it("the failed prop shows the video wording for a clip", () => {
    setup({ failed: true, media: { ...media, kind: "video" } });
    expect(screen.getByText("Couldn’t read this video")).toBeVisible();
  });

  it("Effects and More are disabled, Tag a look opens the picker", async () => {
    const props = setup();
    expect(screen.getByRole("button", { name: "Effects" })).toBeDisabled();
    expect(screen.getByRole("button", { name: "More" })).toBeDisabled();
    await userEvent.click(screen.getByRole("button", { name: "Tag a look" }));
    expect(props.onTagLook).toHaveBeenCalled();
  });

  it("no Tag a look for an account with no looks", () => {
    setup({ onTagLook: null });
    expect(screen.queryByRole("button", { name: "Tag a look" })).toBeNull();
  });

  it("the text tool opens a field capped at 80 characters", async () => {
    const props = setup();
    await userEvent.click(screen.getByRole("button", { name: "Add text" }));
    const field = screen.getByLabelText("Text on your story");
    expect(field).toHaveAttribute("maxlength", "80");
    await userEvent.type(field, "Hi");
    expect(props.onText).toHaveBeenCalled();
  });

  it("Post and Close report", async () => {
    const props = setup();
    await userEvent.click(screen.getByTestId("story-post"));
    expect(props.onPost).toHaveBeenCalled();
    await userEvent.click(screen.getAllByRole("button", { name: "Close" })[0]!);
    expect(props.onClose).toHaveBeenCalled();
  });
});
