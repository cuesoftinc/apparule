// Post detail (Figma "Post Detail" and "Post Permalink"): the dialog and page
// layouts, the comments thread (Author tag, replies, likes), composer, the
// loading and error states, and the signed-out Sign In to Request block.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { Post } from "@/models";
import type { ReelComment } from "@/models/entities/reel";

const postMock = vi.fn();
vi.mock("@/controllers/use-post", () => ({ usePost: () => postMock() }));
const threadMock = vi.fn();
vi.mock("@/controllers/use-reel-comments", async () => {
  const actual = await vi.importActual<
    typeof import("@/controllers/use-reel-comments")
  >("@/controllers/use-reel-comments");
  return { ...actual, useReelComments: () => threadMock() };
});
const authMock = vi.fn();
vi.mock("@/auth/AuthContext", () => ({ useAuth: () => authMock() }));
const fileReport = vi.fn();
vi.mock("@/models/repositories/moderation-repo", () => ({
  moderationRepo: {
    fileReport: (...a: unknown[]) => fileReport(...a),
    block: vi.fn(),
  },
}));
const recipients = vi.fn();
const createChat = vi.fn();
vi.mock("@/models/repositories/messages-repo", () => ({
  messagesRepo: {
    recipients: (...a: unknown[]) => recipients(...a),
    create: (...a: unknown[]) => createChat(...a),
  },
}));
const getProfile = vi.fn();
vi.mock("@/models/repositories/profiles-repo", () => ({
  profilesRepo: { get: (...a: unknown[]) => getProfile(...a) },
}));
const push = vi.fn();
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, back: vi.fn(), replace: vi.fn() }),
}));
const wideMock = vi.fn();
vi.mock("@/components/reels/use-media-query", () => ({
  useMediaQuery: () => wideMock(),
  usePrefersReducedMotion: () => false,
}));

const viewerCurrency = vi.hoisted(() => ({ code: "NGN" as string | null }));
vi.mock("@/controllers/use-viewer-currency", () => ({
  useViewerCurrency: () => viewerCurrency.code,
}));
const fx = vi.hoisted(() => ({
  table: null as import("@/models/entities/fx").FxTable | null,
}));
vi.mock("@/controllers/use-fx-rates", () => ({ useFxRates: () => fx.table }));
import { PostDetailView } from "./PostDetailView";
import { asPost } from "@/models/repositories/post-or-reel";
import { fixtureReel } from "@/components/reels/fixtures";
import { readFxTable } from "@/models/entities/fx";
import { MOCK_FX_RATES } from "@/mocks/fx-rates";
import { ToastProvider } from "../toast-context";

fx.table = readFxTable(MOCK_FX_RATES);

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
  caption:
    "Strapless Ankara dress, cut to your measure and ready in three weeks.",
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
  like_count: 4700,
  comment_count: 86,
  repost_count: 64,
  share_count: 312,
  fits_you: true,
  liked: false,
  saved: false,
  reposted: false,
  created_at: new Date(Date.now() - 19 * 3_600_000).toISOString(),
};

const comment = (over: Partial<ReelComment>): ReelComment => ({
  id: "c1",
  post_id: "post-1",
  parent_id: null,
  author: { id: "a1", username: "chidi.okafor", avatar_url: null },
  body: "This colour on Ankara is stunning",
  like_count: 24,
  liked: false,
  hidden_by_moderation: false,
  created_at: new Date(Date.now() - 2 * 3_600_000).toISOString(),
  ...over,
});

const detail = {
  post,
  loading: false,
  error: null,
  retry: vi.fn(),
  toggleLike: vi.fn().mockResolvedValue(undefined),
  toggleSave: vi.fn().mockResolvedValue(undefined),
  toggleRepost: vi.fn().mockResolvedValue(undefined),
  share: vi.fn().mockResolvedValue(undefined),
  bumpComments: vi.fn(),
  report: vi.fn(),
};

const thread = {
  status: "ready",
  threads: [
    {
      comment: comment({}),
      replies: [],
    },
    {
      comment: comment({
        id: "c2",
        author: { id: "d1", username: "zainab", avatar_url: null },
        body: "@chidi.okafor Thank you! Your measurements are saved.",
        like_count: 9,
      }),
      replies: [
        comment({
          id: "c3",
          parent_id: "c2",
          author: { id: "a3", username: "ada.obi", avatar_url: null },
          body: "Saved it, can I get this in a deeper green?",
          like_count: 3,
        }),
      ],
    },
  ],
  empty: false,
  hasMore: false,
  posting: new Set<string>(),
  sendFailed: false,
  retry: vi.fn(),
  loadMore: vi.fn(),
  send: vi.fn().mockResolvedValue(true),
  toggleLike: vi.fn(),
};

function show(
  props: Partial<React.ComponentProps<typeof PostDetailView>> = {},
) {
  return render(
    <ToastProvider>
      <PostDetailView postId="post-1" {...props} />
    </ToastProvider>,
  );
}

beforeEach(() => {
  vi.clearAllMocks();
  postMock.mockReturnValue(detail);
  threadMock.mockReturnValue(thread);
  authMock.mockReturnValue({
    status: "signed_in",
    account: { id: "acc-me", username: "kiki", avatar_url: null },
  });
  wideMock.mockReturnValue(true);
  recipients.mockResolvedValue({ items: [] });
});

describe("loaded (tablet and desktop)", () => {
  it("draws the header, actions, price row, caption and age", () => {
    show();
    expect(
      screen.getByText("Atelier Zainab", { selector: "span" }),
    ).toBeInTheDocument();
    expect(screen.getByText("Abuja · Made to Measure")).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: /^Like(,|$)/ }),
    ).toBeInTheDocument();
    expect(screen.getByText("4.7k")).toBeInTheDocument();
    expect(screen.getByText("64")).toBeInTheDocument();
    expect(screen.getByText("312")).toBeInTheDocument();
    expect(screen.getByText("£720")).toBeInTheDocument();
    expect(screen.getByText("about ₦1.2m")).toBeInTheDocument();
    expect(screen.getByTestId("fits-badge")).toHaveTextContent("Fits You");
    expect(screen.queryByText("View all 86 comments")).toBeNull();
    expect(screen.getByText("19 hours ago")).toBeInTheDocument();
  });

  it("the dialog bar is Post with a Close", async () => {
    const onClose = vi.fn();
    show({ onClose });
    await userEvent.click(screen.getAllByRole("button", { name: "Close" })[0]);
    expect(onClose).toHaveBeenCalled();
  });

  it("the thread carries the Author tag, @mentions and an indented reply", () => {
    show();
    const rows = screen.getAllByTestId("post-comment");
    expect(rows).toHaveLength(3);
    expect(within(rows[1]).getByText("Author")).toBeInTheDocument();
    expect(within(rows[0]).queryByText("Author")).toBeNull();
    expect(rows[2].className).toContain("ps-14");
    expect(rows[0].className).toContain("ps-3");
    expect(within(rows[0]).getByText("24")).toBeInTheDocument();
  });

  it("Report on someone's comment files a comment report and offers Block", async () => {
    fileReport.mockReset().mockResolvedValue({ id: "r1" });
    show();
    const rows = screen.getAllByTestId("post-comment");
    await userEvent.click(
      within(rows[0]).getByRole("button", {
        name: "Report chidi.okafor's comment",
      }),
    );
    await userEvent.click(screen.getByRole("radio", { name: "Spam or scam" }));
    await userEvent.click(
      screen.getByRole("button", { name: "Submit Report" }),
    );
    expect(fileReport).toHaveBeenCalledWith(
      "comment",
      expect.any(String),
      "spam",
      undefined,
    );
    expect(
      await screen.findByRole("button", { name: "Block chidi.okafor" }),
    ).toBeInTheDocument();
  });

  it("like, repost and save run their optimistic toggles", async () => {
    show();
    await userEvent.click(screen.getByRole("button", { name: /^Like(,|$)/ }));
    await userEvent.click(screen.getByRole("button", { name: /^Repost(,|$)/ }));
    await userEvent.click(screen.getByRole("button", { name: "Save" }));
    expect(detail.toggleLike).toHaveBeenCalled();
    expect(detail.toggleRepost).toHaveBeenCalled();
    expect(detail.toggleSave).toHaveBeenCalled();
  });

  it("a comment like goes to the thread; Reply seeds the composer with the mention", async () => {
    show();
    const row = screen.getAllByTestId("post-comment")[0];
    await userEvent.click(
      within(row).getByRole("button", { name: "Like comment" }),
    );
    expect(thread.toggleLike).toHaveBeenCalledWith("c1");
    await userEvent.click(
      within(row).getByRole("button", { name: "Reply to chidi.okafor" }),
    );
    expect(screen.getByLabelText("Add a comment")).toHaveValue(
      "@chidi.okafor ",
    );
    expect(screen.getByText("Replying to @chidi.okafor")).toBeInTheDocument();
  });

  it("posts a comment, then a reply under its parent", async () => {
    show();
    const field = screen.getByLabelText("Add a comment");
    await userEvent.type(field, "Love it");
    await userEvent.click(screen.getByRole("button", { name: "Post comment" }));
    expect(thread.send).toHaveBeenCalledWith("Love it", null);
    const row = screen.getAllByTestId("post-comment")[0];
    await userEvent.click(
      within(row).getByRole("button", { name: /Reply to/ }),
    );
    await userEvent.type(screen.getByLabelText("Add a comment"), "yes");
    await userEvent.click(screen.getByRole("button", { name: "Post comment" }));
    expect(thread.send).toHaveBeenLastCalledWith("@chidi.okafor yes", "c1");
  });

  it("a quick reaction adds its emoji to the draft", async () => {
    show();
    await userEvent.click(screen.getByRole("button", { name: "React 🔥" }));
    expect(screen.getByLabelText("Add a comment")).toHaveValue("🔥");
  });

  it("Request This Outfit shows only where a request can start", async () => {
    const onRequest = vi.fn();
    const { unmount } = show({ onRequest });
    await userEvent.click(screen.getByTestId("detail-request-cta"));
    expect(onRequest).toHaveBeenCalledWith(post);
    unmount();
    show();
    expect(screen.queryByTestId("detail-request-cta")).toBeNull();
  });
});

describe("Message Designer", () => {
  it("opens the chat with the designer's account, this look attached as a card", async () => {
    getProfile.mockResolvedValue({
      kind: "designer",
      designer: { id: "d1", account_id: "acc-of-d1" },
    });
    createChat.mockResolvedValue({ id: "conv-9" });
    show();
    await userEvent.click(
      screen.getByRole("button", { name: "Message Designer" }),
    );
    expect(createChat).toHaveBeenCalledWith({
      members: ["acc-of-d1"],
      message: {
        kind: "shared_post",
        shared_ref: { type: "post", id: "post-1" },
      },
    });
    expect(push).toHaveBeenCalledWith("/dashboard/messages/conv-9");
  });

  it("a failed open says so and stays on the look", async () => {
    getProfile.mockResolvedValue({
      kind: "designer",
      designer: { id: "d1", account_id: "acc-of-d1" },
    });
    createChat.mockRejectedValue(new Error("x"));
    show();
    await userEvent.click(
      screen.getByRole("button", { name: "Message Designer" }),
    );
    expect(
      await screen.findByText("Couldn't open the chat"),
    ).toBeInTheDocument();
    expect(push).not.toHaveBeenCalled();
  });

  it("is absent signed out and on your own look", () => {
    authMock.mockReturnValue({
      status: "signed_in",
      account: { id: "d1", username: "zainab", avatar_url: null },
    });
    show();
    expect(screen.queryByTestId("message-designer")).toBeNull();
  });

  it("is absent signed out", () => {
    authMock.mockReturnValue({ status: "signed_out", account: null });
    show({ variant: "page", signedOut: true });
    expect(screen.queryByTestId("message-designer")).toBeNull();
  });
});

describe("share", () => {
  it("signed in, the paper plane opens the Send To picker with the designer first", async () => {
    show();
    await userEvent.click(screen.getByRole("button", { name: /^Share(,|$)/ }));
    const sheet = await screen.findByRole("dialog", { name: "Send To" });
    expect(
      within(sheet).getByText("Designer", { selector: "p" }),
    ).toBeVisible();
    expect(
      await within(sheet).findByRole("button", {
        name: "Send to Atelier Zainab",
      }),
    ).toBeVisible();
    expect(within(sheet).getByText("Share Link")).toBeVisible();
  });

  it("signed out, Share copies the link and opens no picker", async () => {
    authMock.mockReturnValue({ status: "signed_out", account: null });
    show({ variant: "page", signedOut: true });
    await userEvent.click(screen.getByRole("button", { name: /^Share(,|$)/ }));
    expect(await screen.findByText("Link copied")).toBeInTheDocument();
    expect(screen.queryByRole("dialog", { name: "Send To" })).toBeNull();
  });
});

describe("a Reel opened by its link", () => {
  it("draws the video post, poster first, with nothing undefined read", () => {
    vi.stubGlobal(
      "IntersectionObserver",
      class {
        observe() {}
        disconnect() {}
      },
    );
    const { price: _price, ...unpriced } = fixtureReel;
    void _price;
    postMock.mockReturnValue({
      ...detail,
      post: asPost({
        ...unpriced,
        playback: {
          state: "ready",
          manifest_url: "https://api.example/hls/master.m3u8",
          poster_url: "/demo/outfit-w10.jpg",
        },
      }),
    });
    show({ variant: "page" });
    const media = screen.getByTestId("post-detail-media");
    expect(
      within(media).getByAltText(fixtureReel.caption!),
    ).toBeInTheDocument();
    expect(screen.getAllByText("Atelier Zainab").length).toBeGreaterThan(0);
    vi.unstubAllGlobals();
  });
});

describe("states", () => {
  it("a post the API cannot find says so and leads home, with no retry", async () => {
    const onClose = vi.fn();
    postMock.mockReturnValue({
      ...detail,
      post: null,
      error: "Not found",
      notFound: true,
    });
    show({ variant: "dialog", onClose });
    expect(screen.getByText("This post isn’t available")).toBeInTheDocument();
    expect(
      screen.getByText("It may have been removed or made private."),
    ).toBeInTheDocument();
    expect(
      screen.queryByRole("button", { name: "Try Again" }),
    ).not.toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Back to Home" }));
    expect(onClose).toHaveBeenCalled();
    expect(push).toHaveBeenCalledWith("/dashboard");
  });
});

describe("page variant", () => {
  it("signed in: the Post bar has Back and no Close", async () => {
    const onBack = vi.fn();
    show({ variant: "page", onBack });
    await userEvent.click(screen.getByRole("button", { name: "Back" }));
    expect(onBack).toHaveBeenCalled();
    expect(screen.queryByRole("button", { name: "Close" })).toBeNull();
  });

  it("signed out: Sign In to Request leads, no composer, no Request control", () => {
    authMock.mockReturnValue({ status: "signed_out", account: null });
    show({ variant: "page", signedOut: true, onRequest: vi.fn() });
    expect(
      screen.getByText(
        "Sign in to request this outfit made to your measurements.",
      ),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("link", { name: "Sign In to Request" }),
    ).toHaveAttribute("href", "/signin");
    expect(screen.queryByLabelText("Add a comment")).toBeNull();
    expect(screen.queryByTestId("detail-request-cta")).toBeNull();
    expect(
      screen.getByRole("heading", { name: "Comments" }),
    ).toBeInTheDocument();
  });
});

describe("phone", () => {
  it("View all comments opens the comments sheet with the thread and composer", async () => {
    wideMock.mockReturnValue(false);
    show();
    expect(screen.queryByTestId("comment-list")).toBeNull();
    await userEvent.click(screen.getByText("View all 86 comments"));
    const sheet = screen.getByRole("dialog", { name: "Comments" });
    expect(within(sheet).getAllByTestId("post-comment")).toHaveLength(3);
    expect(within(sheet).getByLabelText("Add a comment")).toBeInTheDocument();
  });
});

describe("PostDetailView Try On action (R16)", () => {
  beforeEach(() => {
    wideMock.mockReturnValue(true);
    authMock.mockReturnValue({ account: { id: "a", username: "kiki" } });
    threadMock.mockReturnValue({
      status: "ready",
      threads: [],
      empty: true,
      posting: false,
      sendFailed: false,
      hasMore: false,
      send: vi.fn(),
      toggleLike: vi.fn(),
      retry: vi.fn(),
      loadMore: vi.fn(),
    });
  });
  const view = (over: Partial<Post>) => {
    postMock.mockReturnValue({
      post: { ...post, ...over },
      loading: false,
      error: null,
      retry: vi.fn(),
      bumpComments: vi.fn(),
      share: vi.fn(),
      toggleLike: vi.fn(),
      toggleSave: vi.fn(),
      toggleRepost: vi.fn(),
    });
    render(
      <ToastProvider>
        <PostDetailView postId="post-1" variant="page" />
      </ToastProvider>,
    );
  };

  it("links to Try On when the post is try_on_ready", () => {
    view({ try_on_ready: true });
    expect(screen.getByTestId("detail-try-on")).toHaveAttribute(
      "href",
      "/dashboard/try-on/post-1",
    );
  });

  it("shows nothing when it is not", () => {
    view({ try_on_ready: false });
    expect(screen.queryByTestId("detail-try-on")).not.toBeInTheDocument();
  });
});
