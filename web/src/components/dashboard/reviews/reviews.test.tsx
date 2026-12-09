// Reviews (R48): the form, the list with its states, report and reply.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { Review, ReviewPage } from "@/models";

const repo = vi.hoisted(() => ({
  ofDesigner: vi.fn(),
  ofPost: vi.fn(),
  create: vi.fn(),
  reply: vi.fn(),
  uploadPhotos: vi.fn(),
}));
vi.mock("@/models/repositories/reviews-repo", () => ({ reviewsRepo: repo }));
const showToast = vi.fn();
vi.mock("../toast-context", () => ({ useToasts: () => ({ showToast }) }));
vi.mock("../safety/ReportDialog", () => ({
  ReportDialog: ({ subject }: { subject: { kind: string; id: string } }) => (
    <div
      role="dialog"
      aria-label="Report"
    >{`report ${subject.kind} ${subject.id}`}</div>
  ),
}));

import { ReviewFormDialog } from "./ReviewFormDialog";
import { ReviewsDialog, ReviewsLink } from "./ReviewsDialog";

const review = (over: Partial<Review> = {}): Review => ({
  id: "rev-1",
  order_id: null,
  rating: 5,
  body: "The fit was perfect",
  photos: [],
  reviewer: { username: "tunde.o", avatar_url: null },
  reply: null,
  post_id: null,
  created_at: new Date().toISOString(),
  mine: false,
  can_reply: false,
  ...over,
});

const pageOf = (items: Review[]): ReviewPage => ({
  summary: {
    average: items.length ? 4.5 : 0,
    count: items.length,
    stars: [0, 0, 0, 1, 1],
  },
  items,
  next_cursor: null,
});

beforeEach(() => {
  Object.values(repo).forEach((fn) => fn.mockReset());
  showToast.mockReset();
});

describe("ReviewFormDialog", () => {
  const open = () => {
    const onSent = vi.fn();
    render(
      <ReviewFormDialog
        orderId="req-1"
        designerName="maisonbisi"
        open
        onOpenChange={vi.fn()}
        onSent={onSent}
      />,
    );
    return onSent;
  };

  it("needs a star rating and some words before it sends", async () => {
    open();
    const send = screen.getByRole("button", { name: "Send Review" });
    expect(send).toBeDisabled();
    await userEvent.click(screen.getByRole("radio", { name: "4 stars" }));
    expect(send).toBeDisabled();
    await userEvent.type(screen.getByLabelText("Your review"), "Lovely work");
    expect(send).toBeEnabled();
  });

  it("sends the rating, the words and the uploaded photo ids", async () => {
    repo.uploadPhotos.mockResolvedValue(["med-1", "med-2"]);
    repo.create.mockResolvedValue(review({ mine: true }));
    const onSent = open();
    await userEvent.click(screen.getByRole("radio", { name: "5 stars" }));
    await userEvent.type(screen.getByLabelText("Your review"), "Perfect");
    const file = (name: string) =>
      new File(["x"], name, { type: "image/jpeg" });
    await userEvent.upload(screen.getByTestId("review-photo-input"), [
      file("a.jpg"),
      file("b.jpg"),
    ]);
    await userEvent.click(screen.getByRole("button", { name: "Send Review" }));
    await waitFor(() => expect(onSent).toHaveBeenCalled());
    expect(repo.uploadPhotos).toHaveBeenCalledWith(
      "req-1",
      expect.arrayContaining([expect.any(File)]),
      expect.any(Function),
    );
    expect(repo.create).toHaveBeenCalledWith("req-1", {
      rating: 5,
      body: "Perfect",
      photo_ids: ["med-1", "med-2"],
    });
  });

  it("takes at most three photos", async () => {
    open();
    const input = screen.getByTestId("review-photo-input");
    const files = [1, 2, 3, 4].map(
      (n) => new File(["x"], `${n}.jpg`, { type: "image/jpeg" }),
    );
    await userEvent.upload(input, files);
    expect(
      screen.getAllByRole("button", { name: /Remove photo/ }),
    ).toHaveLength(3);
    expect(
      screen.queryByRole("button", { name: "Add a photo" }),
    ).not.toBeInTheDocument();
  });

  it("says so when the review could not be sent", async () => {
    repo.create.mockRejectedValue(new Error("down"));
    open();
    await userEvent.click(screen.getByRole("radio", { name: "3 stars" }));
    await userEvent.type(screen.getByLabelText("Your review"), "Ok");
    await userEvent.click(screen.getByRole("button", { name: "Send Review" }));
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Couldn't send your review",
    );
  });
});

describe("ReviewsDialog", () => {
  const show = () =>
    render(
      <ReviewsDialog
        scope={{ kind: "designer", username: "maisonbisi" }}
        designerName="maisonbisi"
        open
        onOpenChange={vi.fn()}
      />,
    );

  it("shows a skeleton, then the average, the count and each review with its reply", async () => {
    repo.ofDesigner.mockResolvedValue(
      pageOf([
        review(),
        review({
          id: "rev-2",
          rating: 4,
          reply: { body: "Thank you!", created_at: new Date().toISOString() },
        }),
      ]),
    );
    show();
    expect(screen.getByRole("status", { name: "Loading" })).toBeInTheDocument();
    expect(await screen.findByTestId("rating-summary")).toHaveTextContent(
      "4.52 Reviews",
    );
    expect(screen.getAllByTestId("review-card")).toHaveLength(2);
    expect(screen.getByTestId("review-reply")).toHaveTextContent(
      "Reply from maisonbisi",
    );
    expect(screen.getByTestId("review-reply")).toHaveTextContent("Thank you!");
  });

  it("an empty list says there are no reviews yet", async () => {
    repo.ofDesigner.mockResolvedValue(pageOf([]));
    show();
    expect(await screen.findByText(/No reviews yet/)).toBeInTheDocument();
  });

  it("a failed load offers Try Again", async () => {
    repo.ofDesigner.mockRejectedValueOnce(new Error("x"));
    repo.ofDesigner.mockResolvedValue(pageOf([review()]));
    show();
    await userEvent.click(
      await screen.findByRole("button", { name: /Try Again/ }),
    );
    expect(await screen.findAllByTestId("review-card")).toHaveLength(1);
  });

  it("Report opens the report sheet for that review", async () => {
    repo.ofDesigner.mockResolvedValue(pageOf([review()]));
    show();
    await userEvent.click(
      await screen.findByRole("button", { name: "Report this review" }),
    );
    expect(
      screen.getByRole("dialog", { name: "Report", hidden: true }),
    ).toHaveTextContent("report review rev-1");
  });

  it("your own review has no Report, and only the designer can reply once", async () => {
    repo.ofDesigner.mockResolvedValue(
      pageOf([
        review({ id: "mine", mine: true }),
        review({ id: "open", can_reply: true }),
      ]),
    );
    repo.reply.mockResolvedValue(
      review({
        id: "open",
        reply: { body: "Thanks", created_at: new Date().toISOString() },
      }),
    );
    show();
    const cards = await screen.findAllByTestId("review-card");
    expect(
      within(cards[0]!).queryByRole("button", { name: /Report/ }),
    ).not.toBeInTheDocument();
    await userEvent.click(
      within(cards[1]!).getByRole("button", { name: "Reply" }),
    );
    await userEvent.type(screen.getByLabelText("Your reply"), "Thanks");
    await userEvent.click(screen.getByRole("button", { name: "Send Reply" }));
    await waitFor(() =>
      expect(repo.reply).toHaveBeenCalledWith("open", "Thanks"),
    );
    await waitFor(() =>
      expect(screen.getAllByTestId("review-reply")).toHaveLength(1),
    );
  });
});

describe("ReviewsLink", () => {
  it("reads the rating and count, or No Reviews Yet", async () => {
    repo.ofPost.mockResolvedValueOnce(pageOf([review(), review({ id: "b" })]));
    const { unmount } = render(
      <ReviewsLink scope={{ kind: "post", id: "p1" }} designerName="d" />,
    );
    expect(await screen.findByTestId("reviews-entry")).toHaveTextContent(
      "4.5· 2 Reviews",
    );
    unmount();
    repo.ofPost.mockResolvedValueOnce(pageOf([]));
    render(<ReviewsLink scope={{ kind: "post", id: "p2" }} designerName="d" />);
    expect(await screen.findByTestId("reviews-entry")).toHaveTextContent(
      "No Reviews Yet",
    );
  });
});
