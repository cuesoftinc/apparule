// B1 feed — screen-state parity (three-frame rule): loading skeletons,
// empty with explore CTA, default with posts + caught-up divider (MI-6).
import { expectGlyph } from "@/components/ui/test-glyph";
import { Sparkles } from "@/components/icons";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { Post, StoryTrayItem } from "@/models";

const useFeedMock = vi.fn();
vi.mock("@/controllers/use-feed", () => ({
  useFeed: (...a: unknown[]) => useFeedMock(...a),
}));
vi.mock("@/controllers/use-vault", () => ({
  useVault: () => ({
    sessions: [],
    latest: [],
    freshness: null,
    loading: false,
    error: null,
    reload: vi.fn(),
    addManualSession: vi.fn(),
    deleteSession: vi.fn(),
  }),
}));
vi.mock("@/controllers/use-suggestions", () => ({
  useSuggestions: () => ({ rows: [], loading: false, toggleFollow: vi.fn() }),
}));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({
    status: "signed_in",
    account: { username: "kiki.adeyemi", display_name: "Kiki Adeyemi" },
  }),
}));
const trayMock = vi.fn();
vi.mock("@/controllers/use-story-tray", () => ({
  useStoryTray: () => trayMock(),
}));
vi.mock("@/models/repositories/stories-repo", () => ({
  storiesRepo: { forAccount: vi.fn().mockResolvedValue({ items: [] }) },
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push: vi.fn(), back: vi.fn(), replace: vi.fn() }),
}));

import { FeedView } from "./FeedView";
import { ToastProvider } from "../toast-context";

const feedBase = {
  posts: [] as Post[],
  loading: false,
  loadingMore: false,
  error: null,
  caughtUp: false,
  reload: vi.fn(),
  loadMore: vi.fn(),
  toggleLike: vi.fn(),
  toggleSave: vi.fn(),
  toggleRepost: vi.fn(),
  syncPost: vi.fn(),
};

const trayBase = {
  items: [] as StoryTrayItem[],
  loading: false,
  error: false,
  reload: vi.fn(),
  markAccountSeen: vi.fn(),
};
const followed: StoryTrayItem = {
  account: {
    username: "amara.designs",
    display_name: "Amara Designs",
    avatar_url: null,
  },
  unseen: true,
  latest_at: new Date().toISOString(),
  has_live: false,
};

const post: Post = {
  id: "post-1",
  designer: {
    id: "des-amara",
    username: "amara.designs",
    display_name: "Amara Designs",
    avatar_url: null,
    verified: true,
  },
  caption: "Ankara midi gown",
  style_tags: ["ankara"],
  base_price_cents: 4_500_000,
  currency: "NGN",
  turnaround_days: 14,
  media: [
    {
      id: "m0",
      post_id: "post-1",
      url: "/demo/outfit-w00.jpg",
      position: 0,
      alt_text: "Ankara gown",
      width: 1024,
      height: 1280,
    },
  ],
  like_count: 214,
  comment_count: 3,
  liked: false,
  saved: false,
  created_at: new Date().toISOString(),
};

function renderFeed(initialStory: string | null = null) {
  return render(
    <ToastProvider>
      <FeedView initialStory={initialStory} />
    </ToastProvider>,
  );
}

beforeEach(() => {
  vi.stubGlobal(
    "IntersectionObserver",
    class {
      observe() {}
      unobserve() {}
      disconnect() {}
    },
  );
  useFeedMock.mockReset();
  trayMock.mockReset();
  trayMock.mockReturnValue({ ...trayBase, items: [followed] });
});

describe("FeedView — Figma states", () => {
  it("loading: skeleton cards and the loading tray", () => {
    useFeedMock.mockReturnValue({ ...feedBase, loading: true });
    trayMock.mockReturnValue({ ...trayBase, loading: true });
    renderFeed();
    expect(document.querySelector('[aria-busy="true"]')).toBeTruthy();
    expect(screen.getByTestId("story-tray-loading")).toBeInTheDocument();
  });

  it("empty (follows nobody): follow-designers copy + Find Designers", () => {
    useFeedMock.mockReturnValue(feedBase);
    trayMock.mockReturnValue(trayBase);
    renderFeed();
    expect(
      screen.getByText("Follow designers to fill your feed"),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: "Find Designers" }),
    ).toBeInTheDocument();
  });

  it("caught up (follows designers, nothing new): divider then Suggested Looks", () => {
    useFeedMock.mockReturnValue(feedBase);
    renderFeed();
    expect(screen.getByText(/all caught up/i)).toBeInTheDocument();
    expect(screen.getByText("Suggested Looks")).toBeInTheDocument();
  });

  it("error: Couldn't load your feed with Try Again; the freshness card steps aside", () => {
    useFeedMock.mockReturnValue({ ...feedBase, error: "down" });
    renderFeed();
    expect(screen.getByText("Couldn't load your feed")).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: "Try Again" }),
    ).toBeInTheDocument();
    expect(
      screen.queryByLabelText("Measurement freshness"),
    ).not.toBeInTheDocument();
  });

  it("default: posts render with the tray + caught-up divider", () => {
    // the Suggested Looks controller (4th arg) stays empty
    useFeedMock.mockImplementation(
      (_mode: string, _filters: unknown, _tab: string, enabled?: boolean) =>
        enabled === undefined
          ? { ...feedBase, posts: [post], caughtUp: true }
          : feedBase,
    );
    renderFeed();
    expect(screen.getByTestId("feed-list")).toBeInTheDocument();
    expect(screen.getAllByText("Amara Designs").length).toBeGreaterThan(0);
    expect(screen.getByText(/all caught up/i)).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: "Request This Outfit" }),
    ).toBeInTheDocument();
    expect(screen.getByRole("tablist", { name: "Feed tabs" })).toBeVisible();
  });

  it("For You tab requests the For You ranking and says 'Nothing to show yet' when empty", async () => {
    useFeedMock.mockReturnValue(feedBase);
    renderFeed();
    await userEvent.click(screen.getByRole("tab", { name: "For You" }));
    expect(useFeedMock).toHaveBeenCalledWith("feed", undefined, "for_you");
    expect(screen.getByText("Nothing to show yet")).toBeInTheDocument();
    expectGlyph(document.body, Sparkles);
    expect(
      screen.getByRole("button", { name: "Discover" }),
    ).toBeInTheDocument();
  });

  it("a ring opens the story viewer modal", async () => {
    useFeedMock.mockReturnValue({ ...feedBase, posts: [post] });
    renderFeed();
    await userEvent.click(
      screen.getByRole("button", { name: /Amara Designs, new story/ }),
    );
    expect(await screen.findByTestId("story-viewer")).toBeInTheDocument();
  });

  it("a shared story link opens that account's stories at once", async () => {
    useFeedMock.mockReturnValue({ ...feedBase, posts: [post] });
    renderFeed("amara.designs");
    expect(await screen.findByTestId("story-viewer")).toBeInTheDocument();
  });
});
