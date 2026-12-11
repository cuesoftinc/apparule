// The /p/{post_id} permalink for a visitor with no session: the post, its
// caption, designer, price and comments read from the public endpoints, and a
// sign-in call to action in place of like, comment and request.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { Post } from "@/models";
import { ApiError } from "@/lib/api";

const push = vi.fn();
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back: vi.fn() }),
}));
const authMock = vi.fn();
vi.mock("@/auth/AuthContext", () => ({ useAuth: () => authMock() }));
vi.mock("@/components/reels/use-media-query", () => ({
  useMediaQuery: () => true,
}));
vi.mock("@/components/landing/LandingNav", () => ({
  LandingNav: () => <nav aria-label="Landing" />,
}));
vi.mock("@/components/dashboard/DashboardShell", async () => {
  const { ToastProvider } =
    await import("@/components/dashboard/toast-context");
  return {
    DashboardShell: ({ children }: { children: React.ReactNode }) => (
      <ToastProvider>
        <div data-testid="dashboard-shell">{children}</div>
      </ToastProvider>
    ),
  };
});
vi.mock("@/components/dashboard/feed/RequestStepperSheet", () => ({
  RequestStepperSheet: () => null,
}));
vi.mock("@/components/dashboard/feed/PostOptionsSheet", () => ({
  PostOptionsSheet: () => null,
}));

const postsGet = vi.fn();
const postsShare = vi.fn();
const postsLike = vi.fn();
vi.mock("@/models/repositories/posts-repo", () => ({
  postsRepo: {
    get: (...a: unknown[]) => postsGet(...a),
    share: (...a: unknown[]) => postsShare(...a),
    like: (...a: unknown[]) => postsLike(...a),
  },
}));
const commentsGet = vi.fn();
const likeComment = vi.fn();
vi.mock("@/models/repositories/reels-repo", () => ({
  reelsRepo: {
    comments: (...a: unknown[]) => commentsGet(...a),
    likeComment: (...a: unknown[]) => likeComment(...a),
  },
}));
vi.mock("@/lib/copy-text", () => ({ copyText: vi.fn() }));

import { PostPermalink } from "./PostPermalink";

const post: Post = {
  id: "post-1",
  designer: {
    id: "d1",
    username: "zainab",
    display_name: "Atelier Zainab",
    avatar_url: null,
    verified: false,
    city: "Abuja",
  },
  caption: "Strapless Ankara dress, cut to your measure.",
  style_tags: ["ankara"],
  base_price_cents: 72_000,
  currency: "GBP",
  turnaround_days: 21,
  media: [
    {
      id: "m1",
      post_id: "post-1",
      url: "/demo/outfit-w00.jpg",
      position: 0,
      alt_text: "Strapless dress",
      width: 1,
      height: 1,
    },
  ],
  like_count: 12,
  comment_count: 1,
  liked: false,
  saved: false,
  reposted: false,
  created_at: new Date(Date.now() - 3_600_000).toISOString(),
};

beforeEach(() => {
  vi.clearAllMocks();
  authMock.mockReturnValue({ status: "signed_out", account: null });
  postsGet.mockResolvedValue(post);
  commentsGet.mockResolvedValue({
    items: [
      {
        id: "c1",
        post_id: "post-1",
        parent_id: null,
        author: { id: "a1", username: "chidi.okafor", avatar_url: null },
        body: "This colour on Ankara is stunning",
        like_count: 3,
        liked: false,
        hidden_by_moderation: false,
        created_at: new Date(Date.now() - 600_000).toISOString(),
      },
    ],
    next_cursor: null,
  });
});

describe("the permalink for a visitor with no session", () => {
  it("shows the post, designer, price, caption and comments, and a sign-in call to action", async () => {
    render(<PostPermalink postId="post-1" />);
    const post = await screen.findByTestId("post-detail");
    expect(postsGet).toHaveBeenCalledWith("post-1");
    expect(commentsGet).toHaveBeenCalledWith("post-1");
    expect(screen.queryByTestId("dashboard-shell")).toBeNull();
    expect(within(post).getAllByText("Atelier Zainab").length).toBeGreaterThan(
      0,
    );
    expect(
      within(post).getByText(/Strapless Ankara dress/),
    ).toBeInTheDocument();
    expect(within(post).getByText(/£720/)).toBeInTheDocument();
    expect(
      await screen.findByText("This colour on Ankara is stunning"),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("link", { name: "Sign In to Request" }),
    ).toHaveAttribute("href", "/signin");
    expect(screen.queryByLabelText("Add a comment")).toBeNull();
    expect(screen.queryByTestId("detail-request-cta")).toBeNull();
  });

  it("like, save, repost, a comment like and Reply lead to sign in and write nothing", async () => {
    render(<PostPermalink postId="post-1" />);
    await screen.findByTestId("post-detail");
    await screen.findByText("This colour on Ankara is stunning");
    const row = screen.getByTestId("post-comment");
    const actions = [
      screen.getByRole("button", { name: /^Like(,|$)/ }),
      screen.getByRole("button", { name: /^Repost(,|$)/ }),
      screen.getByRole("button", { name: "Save" }),
      within(row).getByRole("button", { name: "Like comment" }),
      within(row).getByRole("button", { name: /Reply to/ }),
    ];
    for (const [i, button] of actions.entries()) {
      await userEvent.click(button);
      expect(push).toHaveBeenCalledTimes(i + 1);
      expect(push).toHaveBeenLastCalledWith("/signin");
    }
    expect(postsLike).not.toHaveBeenCalled();
    expect(likeComment).not.toHaveBeenCalled();
  });

  it("Share copies the link and counts nothing", async () => {
    render(<PostPermalink postId="post-1" />);
    await screen.findByTestId("post-detail");
    await userEvent.click(screen.getByRole("button", { name: /^Share(,|$)/ }));
    expect(await screen.findByText("Link copied")).toBeInTheDocument();
    expect(postsShare).not.toHaveBeenCalled();
  });

  it("a post that is not public reads as not available", async () => {
    postsGet.mockRejectedValue(new ApiError("not_found", "Not found", 404));
    render(<PostPermalink postId="private-one" />);
    expect(
      await screen.findByText("This post isn't available"),
    ).toBeInTheDocument();
  });

  it("a signed-in visitor gets the dashboard shell and keeps the write actions", async () => {
    authMock.mockReturnValue({
      status: "signed_in",
      account: { id: "me", username: "kiki", avatar_url: null },
    });
    postsLike.mockResolvedValue(undefined);
    render(<PostPermalink postId="post-1" />);
    await screen.findByTestId("post-detail");
    expect(screen.getByTestId("dashboard-shell")).toBeInTheDocument();
    expect(
      screen.queryByRole("link", { name: "Sign In to Request" }),
    ).toBeNull();
    await userEvent.click(screen.getByRole("button", { name: /^Like(,|$)/ }));
    await waitFor(() => expect(postsLike).toHaveBeenCalledWith("post-1"));
    expect(push).not.toHaveBeenCalled();
  });
});
