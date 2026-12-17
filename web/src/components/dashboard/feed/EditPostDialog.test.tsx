import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { beforeEach, describe, expect, it, vi } from "vitest";
import type { Post } from "@/models";

const update = vi.fn();
vi.mock("@/models/repositories/posts-repo", () => ({
  postsRepo: { update: (...args: unknown[]) => update(...args) },
}));
vi.mock("../toast-context", () => ({
  useToasts: () => ({ showToast: vi.fn() }),
}));
vi.mock("@/controllers/post-events", () => ({ announcePostEdited: vi.fn() }));

import { EditPostDialog } from "./EditPostDialog";

const post = {
  id: "p1",
  caption: "Gown",
  base_price_cents: null,
  currency: "",
  turnaround_days: 14,
  garment_length_cm: null,
  garment_length_wanted: true,
} as unknown as Post;

describe("EditPostDialog front photo", () => {
  it("tells the author a back-only post needs a photo of the front, and says nothing otherwise", () => {
    const text = /show only the back of the garment/i;
    const { rerender } = render(
      <EditPostDialog
        post={{ ...post, front_photo_wanted: true }}
        onOpenChange={() => {}}
      />,
    );
    expect(screen.getByText(text)).toBeInTheDocument();
    rerender(<EditPostDialog post={post} onOpenChange={() => {}} />);
    expect(screen.queryByText(text)).not.toBeInTheDocument();
  });
});

describe("EditPostDialog garment length", () => {
  beforeEach(() => {
    update.mockReset();
    update.mockResolvedValue(post);
  });

  it("asks for the length when the photo cuts off the hem, and sends it", async () => {
    render(<EditPostDialog post={post} onOpenChange={() => {}} />);
    expect(screen.getByText(/cuts off the hem/i)).toBeInTheDocument();
    await userEvent.type(screen.getByLabelText("Garment length (cm)"), "138");
    await userEvent.click(screen.getByRole("button", { name: "Save" }));
    await waitFor(() => expect(update).toHaveBeenCalled());
    expect(update.mock.calls[0]![1]).toMatchObject({ garment_length_cm: 138 });
  });

  it("leaves the length out of the edit when it did not change, and refuses one out of range", async () => {
    render(
      <EditPostDialog
        post={{ ...post, garment_length_wanted: false }}
        onOpenChange={() => {}}
      />,
    );
    await userEvent.type(screen.getByLabelText("Garment length (cm)"), "5");
    expect(screen.getByRole("button", { name: "Save" })).toBeDisabled();
    await userEvent.clear(screen.getByLabelText("Garment length (cm)"));
    await userEvent.click(screen.getByRole("button", { name: "Save" }));
    await waitFor(() => expect(update).toHaveBeenCalled());
    expect(update.mock.calls[0]![1]).not.toHaveProperty("garment_length_cm");
    expect(update.mock.calls[0]![1]).not.toHaveProperty("clear_garment_length");
  });
});
