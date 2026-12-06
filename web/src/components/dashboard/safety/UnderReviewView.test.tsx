import { beforeEach, describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";
import type { ReviewStatus } from "@/models";
import { UnderReviewView } from "./UnderReviewView";

const push = vi.fn();
const reload = vi.fn();
let state: {
  review: ReviewStatus | null;
  loading: boolean;
  error: boolean;
  forbidden: boolean;
};

vi.mock("next/navigation", () => ({ useRouter: () => ({ push }) }));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({ account: { username: "kiki.adeyemi" } }),
}));
vi.mock("@/controllers/use-moderation", () => ({
  useReviewStatus: () => ({ ...state, reload }),
}));

const REVIEW: ReviewStatus = {
  post_id: "post-review-1",
  caption: "Strapless Ankara dress, cut to your measurements.",
  thumb_url: "/demo/outfit-w01.jpg",
  created_at: new Date().toISOString(),
  step: 2,
  steps: 4,
  reason: "We could not confirm it is fashion, so a person is taking a look.",
};

beforeEach(() => {
  push.mockReset();
  reload.mockReset();
  state = { review: REVIEW, loading: false, error: false, forbidden: false };
});

describe("UnderReviewView", () => {
  it("says why the post is held, where it stands and what happens next", () => {
    render(<UnderReviewView postId="post-review-1" />);
    expect(
      screen.getByRole("heading", { name: "Under Review" }),
    ).toBeInTheDocument();
    expect(screen.getByTestId("review-banner")).toHaveTextContent(
      "Your post is under review",
    );
    expect(screen.getByTestId("review-banner")).toHaveTextContent(
      "We could not confirm it is fashion",
    );
    expect(screen.getByText(REVIEW.caption)).toBeInTheDocument();
    expect(
      screen.getByText("Posted today · Hidden until reviewed"),
    ).toBeInTheDocument();
    expect(screen.getByText("Step 2 of 4 · In Review")).toBeInTheDocument();
    expect(screen.getByTestId("review-progress").children).toHaveLength(4);
    expect(screen.getByText("What Happens Next")).toBeInTheDocument();
    expect(screen.getAllByRole("listitem")).toHaveLength(3);
    expect(
      screen.getByRole("link", { name: "Read Community Guidelines" }),
    ).toHaveAttribute("target", "_blank");
  });

  it("Back to Profile and the back arrow go to the own profile", () => {
    render(<UnderReviewView postId="post-review-1" />);
    fireEvent.click(screen.getByRole("button", { name: "Back to Profile" }));
    expect(push).toHaveBeenLastCalledWith("/dashboard/kiki.adeyemi");
    fireEvent.click(screen.getByRole("button", { name: "Back to profile" }));
    expect(push).toHaveBeenCalledTimes(2);
  });

  it("loading is a skeleton with Back to Profile off", () => {
    state = { review: null, loading: true, error: false, forbidden: false };
    render(<UnderReviewView postId="post-review-1" />);
    expect(screen.getByRole("status", { name: "Loading" })).toHaveAttribute(
      "aria-busy",
      "true",
    );
    expect(
      screen.getByRole("button", { name: "Back to Profile" }),
    ).toBeDisabled();
    expect(screen.queryByTestId("review-banner")).toBeNull();
  });

  it("an error offers Try Again", () => {
    state = { review: null, loading: false, error: true, forbidden: false };
    render(<UnderReviewView postId="post-review-1" />);
    expect(screen.getByRole("alert")).toHaveTextContent(
      "Couldn’t load this review",
    );
    fireEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(reload).toHaveBeenCalledTimes(1);
  });

  it("anyone but the owner sees no access", () => {
    state = { review: null, loading: false, error: false, forbidden: true };
    render(<UnderReviewView postId="post-review-1" />);
    expect(screen.getByText("You can’t view this review")).toBeInTheDocument();
    expect(
      screen.getByText(
        "Only the person who posted it can see its review status.",
      ),
    ).toBeInTheDocument();
    expect(screen.queryByTestId("review-banner")).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "Back to Profile" }));
    expect(push).toHaveBeenCalledWith("/dashboard/kiki.adeyemi");
  });
});
